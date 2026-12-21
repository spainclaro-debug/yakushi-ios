#import "YKExtensionCatalog.h"
#import "YKServerManager.h"

#import <CommonCrypto/CommonDigest.h>
#include <spawn.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#import <zlib.h>

extern char **environ;

static NSString *const YKRepositoriesDefaultsKey = @"YakushiExtensionRepositories";
static NSString *const YKSelectedRepositoryKey = @"YakushiSelectedRepository";
static NSString *const YKDefaultRepositoryLink = @"https://github.com/spainclaro-debug/tanoshi-extension";
static NSString *const YKKeiyoushiRepositoryLink = @"https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb";
static const NSTimeInterval YKRequestTimeout = 20.0;
static const long long YKMinimumPluginBytes = 256 * 1024;


/// Minimal protobuf wire reader for Keiyoushi's gzip'd `index.pb`
/// (Mihon 0.20+ `index.proto`): only the wire types the index uses.
@interface YKProtoReader : NSObject
@property (nonatomic, strong) NSData *data;
@property (nonatomic, assign) NSUInteger position;
- (instancetype)initWithData:(NSData *)data;
- (BOOL)hasMore;
- (uint64_t)varint;
- (NSData *)bytes;
- (void)skip:(NSUInteger)count;
@end

@implementation YKProtoReader
- (instancetype)initWithData:(NSData *)data {
    if ((self = [super init])) { _data = data ?: [NSData data]; _position = 0; }
    return self;
}
- (BOOL)hasMore { return self.position < self.data.length; }
- (uint64_t)varint {
    const uint8_t *bytes = self.data.bytes;
    NSUInteger length = self.data.length;
    uint64_t result = 0;
    int shift = 0;
    while (self.position < length && shift < 64) {
        uint8_t byte = bytes[self.position++];
        result |= ((uint64_t)(byte & 0x7F)) << shift;
        if ((byte & 0x80) == 0) { return result; }
        shift += 7;
    }
    return result;
}
- (NSData *)bytes {
    uint64_t length = [self varint];
    if (length == 0 || self.position + length > self.data.length) {
        if (self.position + length > self.data.length) { self.position = self.data.length; }
        return [NSData data];
    }
    NSData *result = [self.data subdataWithRange:NSMakeRange(self.position, (NSUInteger)length)];
    self.position += (NSUInteger)length;
    return result;
}
- (void)skip:(NSUInteger)count {
    self.position = MIN(self.position + count, self.data.length);
}
@end

static NSString *YKUTF8String(NSData *data) {
    if (!data.length) { return @""; }
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
}

@interface YKExtensionEntry ()
@property (nonatomic, strong) NSArray<NSString *> *bundledNameList;
@property (nonatomic, strong) NSArray<NSString *> *installedNameList;
@property (nonatomic, assign, readwrite) BOOL updateAvailable;
@property (nonatomic, copy) NSArray<NSString *> *languageList;
@property (nonatomic, assign, readwrite) BOOL disabled;
@end

@implementation YKExtensionEntry

- (BOOL)hasIOSBuild {
    return self.iosURL.length > 0;
}

- (BOOL)bundled {
    return [self.bundledNameList containsObject:self.name];
}

- (BOOL)installed {
    return [self.installedNameList containsObject:self.name];
}

- (NSArray<NSString *> *)languages {
    return self.languageList ?: @[];
}

- (NSString *)statusText {
    if (self.disabled) {
        return (self.installed || self.bundled) ? @"Installed · Disabled" : @"Disabled";
    }
    if (self.updateAvailable) {
        return (self.installed || self.bundled) ? @"Installed · Update available" : @"Update available";
    }
    if (self.installed) { return @"Installed · Latest"; }
    if (self.bundled) { return @"Built in · Latest"; }
    return self.hasIOSBuild ? @"Not installed" : @"Android only";
}

@end

@implementation YKRepository
@end

@interface YKExtensionCatalog ()
@property (nonatomic, strong) NSMutableArray<YKRepository *> *mutableRepositories;
@end

@implementation YKExtensionCatalog

+ (instancetype)shared {
    static YKExtensionCatalog *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[YKExtensionCatalog alloc] init]; });
    return shared;
}

- (instancetype)init {
    if ((self = [super init])) {
        _mutableRepositories = [NSMutableArray array];
        YKRepository *defaults = [YKRepository new];
        defaults.catalogURL = YKDefaultRepositoryLink;
        defaults.label = @"tanoshi-extension (default)";
        defaults.isDefault = YES;
        defaults.builtin = YES;
        [_mutableRepositories addObject:defaults];

        // Keiyoushi/Tachiyomi extension index (JVM JAR builds run on iOS).
        YKRepository *keiyoushi = [YKRepository new];
        keiyoushi.catalogURL = YKKeiyoushiRepositoryLink;
        keiyoushi.label = @"keiyoushi/extensions";
        keiyoushi.builtin = YES;
        keiyoushi.keiyoushi = YES;
        [_mutableRepositories addObject:keiyoushi];

        NSArray<NSString *> *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:YKRepositoriesDefaultsKey];
        for (NSString *catalogURL in stored) {
            if (![catalogURL isKindOfClass:[NSString class]]) { continue; }
            if ([catalogURL isEqualToString:defaults.catalogURL] ||
                [catalogURL isEqualToString:YKKeiyoushiRepositoryLink]) { continue; }
            YKRepository *repo = [YKRepository new];
            repo.catalogURL = catalogURL;
            repo.label = [self labelForRepositoryURL:catalogURL];
            repo.keiyoushi = [self URLIsKeiyoushi:catalogURL];
            [_mutableRepositories addObject:repo];
        }
    }
    return self;
}

- (NSArray<YKRepository *> *)repositories {
    return [self.mutableRepositories copy];
}

#pragma mark - Filesystem state

- (NSString *)bundledPluginsDirectory {
    return [[NSBundle mainBundle] pathForResource:@"plugins" ofType:nil];
}

- (NSString *)installedPluginsDirectory {
    return [YKServerManager shared].pluginsDirectory;
}

- (NSArray<NSString *> *)namesInDirectory:(NSString *)directory extension:(NSString *)extension {
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    if (!directory) { return names; }
    for (NSString *file in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory error:nil]) {
        if (![file.pathExtension isEqualToString:extension]) { continue; }
        [names addObject:file.stringByDeletingPathExtension];
    }
    return names;
}

- (NSArray<NSString *> *)bundledNames {
    return [self namesInDirectory:[self bundledPluginsDirectory] extension:@"dylib"];
}

- (NSArray<NSString *> *)installedNames {
    return [self namesInDirectory:[self installedPluginsDirectory] extension:@"dylib"];
}

#pragma mark - Repository management

- (NSString *)labelForRepositoryURL:(NSString *)catalogURL {
    NSURL *url = [NSURL URLWithString:catalogURL];
    if ([url.host containsString:@"github.com"]) {
        return [url.path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    }
    if ([url.host containsString:@"githubusercontent.com"]) {
        NSArray<NSString *> *parts = [url.path componentsSeparatedByString:@"/"];
        if (parts.count >= 3) {
            return [NSString stringWithFormat:@"%@/%@", parts[1], parts[2]];
        }
    }
    return [NSString stringWithFormat:@"%@%@", url.host ?: @"", url.path ?: @""];
}

- (BOOL)isAllowedURLString:(NSString *)string {
    NSURL *url = [NSURL URLWithString:string];
    if (!url.host.length) { return NO; }
    if ([url.scheme.lowercaseString isEqualToString:@"https"]) { return YES; }
    // Plain HTTP is only accepted for self-hosted repositories on the LAN.
    if (![url.scheme.lowercaseString isEqualToString:@"http"]) { return NO; }
    NSString *host = url.host;
    if ([host isEqualToString:@"localhost"] || [host isEqualToString:@"127.0.0.1"]) { return YES; }
    if ([host hasPrefix:@"192.168."] || [host hasPrefix:@"10."] || [host hasSuffix:@".local"]) { return YES; }
    if ([host hasPrefix:@"172."]) {
        NSArray<NSString *> *parts = [host componentsSeparatedByString:@"."];
        if (parts.count > 1) {
            NSInteger second = [parts[1] integerValue];
            if (second >= 16 && second <= 31) { return YES; }
        }
    }
    return NO;
}

- (void)addRepositoryFromInput:(NSString *)input
                    completion:(void (^)(YKRepository *_Nullable, NSString *_Nullable))completion {
    NSString *trimmed = [input stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!trimmed.length) {
        completion(nil, @"Enter a repository link or a catalog .json URL");
        return;
    }
    if ([trimmed hasPrefix:@"github.com/"]) { trimmed = [@"https://" stringByAppendingString:trimmed]; }
    NSLog(@"Yakushi: addRepository input=%@", trimmed);

    NSArray<NSString *> *candidates = nil;
    if ([trimmed containsString:@"github.com/"] && ![trimmed containsString:@"/raw/"]) {
        NSString *path = [[NSURL URLWithString:trimmed].path stringByTrimmingCharactersInSet:
                          [NSCharacterSet characterSetWithCharactersInString:@"/"]];
        path = [path stringByReplacingOccurrencesOfString:@".git" withString:@""];
        NSArray<NSString *> *parts = [path componentsSeparatedByString:@"/"];
        if (parts.count < 2) {
            completion(nil, @"Use https://github.com/owner/repo");
            return;
        }
        NSMutableArray<NSString *> *urls = [NSMutableArray array];
        for (NSString *branch in @[@"main", @"master", @"repo"]) {
            NSString *base = [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/%@/%@",
                              parts[0], parts[1], branch];
            for (NSString *suffix in @[@"ios/extensions/index.json",
                                       @"ios/index.json",
                                       @"tanoshi-extensions-ios.json",
                                       @"tanoshi-extensions.json",
                                       @"android/extensions/index.json",
                                       @"index.pb",
                                       @"index.json",
                                       @"index.min.json"]) {
                [urls addObject:[base stringByAppendingPathComponent:suffix]];
            }
        }
        candidates = urls;
    } else {
        NSString *lower = trimmed.lowercaseString;
        if (![lower hasSuffix:@".json"] && ![lower hasSuffix:@".pb"]) {
            completion(nil, @"Enter a direct https://…json/.pb catalog URL or a https://github.com/owner/repo link");
            return;
        }
        if (![self isAllowedURLString:trimmed]) {
            completion(nil, @"Only https:// links (or http:// on your local network) are supported");
            return;
        }
        candidates = @[trimmed];
    }

    NSLog(@"Yakushi: probing %lu candidate(s)", (unsigned long)candidates.count);
    [self probeCandidates:candidates index:0 completion:^(NSString *_Nullable catalogURL, NSString *_Nullable error) {
        if (!catalogURL) {
            completion(nil, error ?: @"No extension catalog found at that repository");
            return;
        }
        for (YKRepository *existing in self.mutableRepositories) {
            if ([existing.catalogURL isEqualToString:catalogURL]) {
                completion(existing, nil);
                return;
            }
        }
        YKRepository *repo = [YKRepository new];
        repo.catalogURL = catalogURL;
        repo.label = [self labelForRepositoryURL:catalogURL];
        repo.keiyoushi = [self URLIsKeiyoushi:catalogURL];
        [self.mutableRepositories addObject:repo];
        [self persistRepositories];
        completion(repo, nil);
    }];
}

- (void)probeCandidates:(NSArray<NSString *> *)candidates
                  index:(NSUInteger)index
             completion:(void (^)(NSString *_Nullable, NSString *_Nullable))completion {
    if (index >= candidates.count) {
        completion(nil, @"No extension catalog found (tried index.json, index.pb, ios/extensions/index.json, …)");
        return;
    }
    NSString *candidate = candidates[index];
    YKRepository *probe = [YKRepository new];
    probe.catalogURL = candidate;
    probe.label = [self labelForRepositoryURL:candidate];
    probe.keiyoushi = [self URLIsKeiyoushi:candidate];
    [self fetchDataFromURL:candidate completion:^(NSData *data, NSString *error) {
        NSArray<YKExtensionEntry *> *entries = data
            ? [self parseCatalogData:data repository:probe error:nil] : nil;
        NSLog(@"Yakushi: probe %@ -> %@ error=%@", candidate,
              entries ? [NSString stringWithFormat:@"%lu entries", (unsigned long)entries.count] : @"nil",
              error ?: @"-");
        if (entries) { completion(candidate, nil); }
        else { [self probeCandidates:candidates index:index + 1 completion:completion]; }
    }];
}

- (YKRepository *)repositoryForURL:(NSString *)catalogURL {
    if (!catalogURL.length) { return nil; }
    for (YKRepository *repo in self.mutableRepositories) {
        if ([repo.catalogURL isEqualToString:catalogURL]) { return repo; }
    }
    return nil;
}

- (void)rememberSelectedRepositoryURL:(NSString *)catalogURL {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (catalogURL.length) {
        [defaults setObject:catalogURL forKey:YKSelectedRepositoryKey];
    } else {
        [defaults removeObjectForKey:YKSelectedRepositoryKey];
    }
}

- (NSString *)rememberedSelectedRepositoryURL {
    NSString *value = [[NSUserDefaults standardUserDefaults] stringForKey:YKSelectedRepositoryKey];
    return value.length ? value : nil;
}

- (void)removeRepository:(YKRepository *)repository {
    if (repository.builtin) { return; }
    [self.mutableRepositories removeObject:repository];
    [self persistRepositories];
}

- (void)persistRepositories {
    NSMutableArray<NSString *> *stored = [NSMutableArray array];
    for (YKRepository *repo in self.mutableRepositories) {
        if (repo.builtin) { continue; }
        [stored addObject:repo.catalogURL];
    }
    [[NSUserDefaults standardUserDefaults] setObject:stored forKey:YKRepositoriesDefaultsKey];
}

#pragma mark - Catalog loading

- (void)fetchDataFromURL:(NSString *)urlString completion:(void (^)(NSData *_Nullable, NSString *_Nullable))completion {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { completion(nil, @"Invalid URL"); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:YKRequestTimeout];
    [request setValue:@"Yakushi-iOS" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error.localizedDescription); return; }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status < 200 || status > 299 || !data.length) {
            completion(nil, [NSString stringWithFormat:@"HTTP %ld", (long)status]);
            return;
        }
        completion(data, nil);
    }];
    [task resume];
}



- (void)fetchJSONFromURL:(NSString *)urlString completion:(void (^)(id _Nullable, NSString *_Nullable))completion {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        completion(nil, @"Invalid URL");
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:YKRequestTimeout];
    [request setValue:@"Yakushi-iOS" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            completion(nil, error.localizedDescription);
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status < 200 || status > 299 || !data.length) {
            NSLog(@"Yakushi: HTTP %ld for %@ (%lu bytes)", (long)status, url, (unsigned long)data.length);
            completion(nil, [NSString stringWithFormat:@"HTTP %ld", (long)status]);
            return;
        }
        NSError *jsonError = nil;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
        if (!json) {
            completion(nil, jsonError.localizedDescription ?: @"Invalid JSON");
            return;
        }
        completion(json, nil);
    }];
    [task resume];
}

- (void)loadCatalogForRepository:(YKRepository *)repository
                      completion:(void (^)(NSArray<YKExtensionEntry *> *_Nullable, NSString *_Nullable))completion {
    NSMutableArray<NSString *> *candidates = [NSMutableArray array];
    if (repository.isDefault) {
        NSString *base = @"https://raw.githubusercontent.com/spainclaro-debug/tanoshi-extension";
        [candidates addObject:[base stringByAppendingString:@"/main/ios/extensions/index.json"]];
        [candidates addObject:[base stringByAppendingString:@"/main/tanoshi-extensions.json"]];
        [candidates addObject:[base stringByAppendingString:@"/main/android/extensions/index.json"]];
    } else {
        [candidates addObject:repository.catalogURL];
    }

    [self tryCatalogCandidates:candidates index:0 repository:repository completion:completion];
}

- (void)tryCatalogCandidates:(NSArray<NSString *> *)candidates
                       index:(NSUInteger)index
                  repository:(YKRepository *)repository
                  completion:(void (^)(NSArray<YKExtensionEntry *> *_Nullable, NSString *_Nullable))completion {
    if (index >= candidates.count) {
        completion(nil, @"Could not load the repository catalog");
        return;
    }
    NSString *candidate = candidates[index];
    [self fetchDataFromURL:candidate completion:^(NSData *data, NSString *error) {
        NSArray<YKExtensionEntry *> *entries = data
            ? [self parseCatalogData:data repository:repository error:nil] : nil;
        if (entries) {
            completion(entries, nil);
        } else {
            [self tryCatalogCandidates:candidates index:index + 1 repository:repository completion:completion];
        }
    }];
}

- (BOOL)URLIsKeiyoushi:(NSString *)urlString {
    NSString *lower = urlString.lowercaseString;
    return [lower hasSuffix:@".pb"];
}

- (NSData *)gunzipIfNeeded:(NSData *)data {
    if (data.length < 2) { return data; }
    const uint8_t *bytes = data.bytes;
    if (bytes[0] != 0x1f || bytes[1] != 0x8b) { return data; }
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (inflateInit2(&stream, 16 + MAX_WBITS) != Z_OK) { return data; }
    stream.next_in = (Bytef *)bytes;
    stream.avail_in = (uInt)data.length;
    NSMutableData *output = [NSMutableData data];
    uint8_t buffer[65536];
    int status = Z_OK;
    while (status == Z_OK) {
        stream.next_out = buffer;
        stream.avail_out = sizeof(buffer);
        status = inflate(&stream, Z_NO_FLUSH);
        if (status != Z_OK && status != Z_STREAM_END) { break; }
        [output appendBytes:buffer length:sizeof(buffer) - stream.avail_out];
    }
    inflateEnd(&stream);
    return status == Z_STREAM_END && output.length ? output : data;
}

/// Parses either the Tanoshi catalog JSON (an `extensions` array with `url` /
/// `ios` objects) or a Keiyoushi/Tachiyomi index (JSON or gzip'd protobuf).
- (NSArray<YKExtensionEntry *> *)parseCatalogData:(NSData *)raw
                                       repository:(YKRepository *)repository
                                            error:(NSString **)errorOut {
    NSData *data = [self gunzipIfNeeded:raw];
    const uint8_t *bytes = data.bytes;
    NSUInteger i = 0;
    while (i < data.length && (bytes[i] == ' ' || bytes[i] == '\n' ||
                               bytes[i] == '\r' || bytes[i] == '\t')) { i++; }
    BOOL isJSON = i < data.length && (bytes[i] == '{' || bytes[i] == '[');
    if (isJSON) {
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (!json) {
            if (errorOut) { *errorOut = @"Invalid JSON"; }
            return nil;
        }
        NSArray *extensions = nil;
        if ([json isKindOfClass:[NSArray class]]) {
            extensions = json;
        } else if ([json isKindOfClass:[NSDictionary class]]) {
            NSDictionary *dict = json;
            if ([dict[@"extensions"] isKindOfClass:[NSArray class]]) { extensions = dict[@"extensions"]; }
            else if ([dict[@"extensionList"] isKindOfClass:[NSArray class]]) { extensions = dict[@"extensionList"]; }
        }
        if (!extensions) {
            if (errorOut) { *errorOut = @"Unrecognised catalog JSON"; }
            return nil;
        }
        if ([self looksLikeKeiyoushiExtensions:extensions] || repository.keiyoushi) {
            repository.keiyoushi = YES;
            return [self keiyoushiEntriesFromJSONArray:extensions repository:repository];
        }
        return [self tanoshiEntriesFromJSONArray:extensions repository:repository];
    }

    NSArray<YKExtensionEntry *> *entries = [self keiyoushiEntriesFromProtobuf:data repository:repository];
    if (entries) {
        repository.keiyoushi = YES;
        return entries;
    }
    if (errorOut) { *errorOut = @"Unrecognised catalog format"; }
    return nil;
}

- (BOOL)looksLikeKeiyoushiExtensions:(NSArray *)extensions {
    NSDictionary *first = [extensions.firstObject isKindOfClass:[NSDictionary class]] ? extensions.firstObject : nil;
    return first[@"resources"] != nil || first[@"packageName"] != nil || first[@"pkg"] != nil;
}

#pragma mark - Tanoshi catalog entries

- (NSArray<YKExtensionEntry *> *)tanoshiEntriesFromJSONArray:(NSArray *)raw
                                                  repository:(YKRepository *)repository {
    NSArray<NSString *> *bundled = self.bundledNames;
    NSMutableSet<NSString *> *userInstalled = [NSMutableSet setWithArray:self.installedNames];
    // The app stages every bundled plugin into the plugins directory at
    // startup, so an identical file there is the built-in copy, not an
    // install. Only files that differ count as user-installed.
    for (NSString *name in bundled) {
        if (![userInstalled containsObject:name]) { continue; }
        NSString *installedPath = [[self installedPluginsDirectory]
                                   stringByAppendingPathComponent:[name stringByAppendingString:@".dylib"]];
        NSString *bundledPath = [[self bundledPluginsDirectory]
                                 stringByAppendingPathComponent:[name stringByAppendingString:@".dylib"]];
        if ([[self sha256OfFile:installedPath] isEqualToString:[self sha256OfFile:bundledPath]]) {
            [userInstalled removeObject:name];
        }
    }
    NSArray<NSString *> *installed = userInstalled.allObjects;
    NSSet<NSString *> *disabled = [self disabledNames];
    NSDictionary<NSString *, NSString *> *manifest = [self installManifest];
    NSMutableArray<YKExtensionEntry *> *entries = [NSMutableArray array];
    for (NSDictionary *item in raw) {
        if (![item isKindOfClass:[NSDictionary class]]) { continue; }
        NSString *name = item[@"name"];
        if (![name isKindOfClass:[NSString class]] || !name.length) { continue; }
        YKExtensionEntry *entry = [YKExtensionEntry new];
        entry.name = name;
        entry.displayName = [item[@"displayName"] isKindOfClass:[NSString class]] ? item[@"displayName"] : name;
        entry.summary = [item[@"description"] isKindOfClass:[NSString class]] ? item[@"description"] : @"";
        entry.url = [item[@"url"] isKindOfClass:[NSString class]] ? item[@"url"] : nil;
        entry.sha256 = [item[@"sha256"] isKindOfClass:[NSString class]] ? item[@"sha256"] : nil;
        entry.size = [item[@"size"] isKindOfClass:[NSNumber class]] ? [item[@"size"] longLongValue] : 0;
        NSDictionary *ios = [item[@"ios"] isKindOfClass:[NSDictionary class]] ? item[@"ios"] : nil;
        if (ios) {
            entry.iosURL = [ios[@"url"] isKindOfClass:[NSString class]] ? ios[@"url"] : nil;
            entry.iosSHA256 = [ios[@"sha256"] isKindOfClass:[NSString class]] ? ios[@"sha256"] : nil;
            entry.iosSize = [ios[@"size"] isKindOfClass:[NSNumber class]] ? [ios[@"size"] longLongValue] : 0;
        }
        entry.repositoryLabel = repository.label;
        entry.sourceKind = @"tanoshi";
        entry.bundledNameList = bundled;
        entry.installedNameList = installed;
        entry.languageList = [YKExtensionCatalog languageTagsFromSummary:entry.summary];
        entry.disabled = [disabled containsObject:[entry.name lowercaseString]];
        // Update available: the catalog hash recorded when this copy was
        // installed differs from the catalog's current iOS build. The
        // installed dylib is ad-hoc signed on device, so its own SHA-256 no
        // longer matches the published (unsigned) file — comparing the file
        // directly would report every source as updatable forever.
        NSString *installedPath = [[self installedPluginsDirectory]
                                   stringByAppendingPathComponent:
                                   [name stringByAppendingString:@".dylib"]];
        BOOL present = [[NSFileManager defaultManager] fileExistsAtPath:installedPath]
                    || entry.bundled;
        NSString *recorded = manifest[name];
        if (entry.iosSHA256.length && present) {
            entry.updateAvailable =
                !(recorded.length && [recorded isEqualToString:entry.iosSHA256]);
        }
        [entries addObject:entry];
    }
    return entries;
}

#pragma mark - Keiyoushi catalog entries

- (YKExtensionEntry *)keiyoushiEntryWithName:(NSString *)name
                                 packageName:(NSString *)packageName
                                  versionName:(NSString *)versionName
                                extensionLib:(NSString *)extensionLib
                                       nsfw:(BOOL)nsfw
                                  languages:(NSArray<NSString *> *)languages
                                 sourceCount:(NSUInteger)sourceCount
                                      jarURL:(NSString *)jarURL
                                     iconURL:(NSString *)iconURL
                                  repository:(YKRepository *)repository {
    if (!name.length) { return nil; }
    YKExtensionEntry *entry = [YKExtensionEntry new];
    entry.name = name;
    entry.displayName = name;
    entry.sourceKind = @"keiyoushi";
    entry.packageName = packageName;
    entry.versionName = versionName;
    entry.nsfw = nsfw;
    entry.sourceCount = sourceCount;
    entry.jarURL = jarURL.length ? jarURL : nil;
    entry.iconURL = iconURL.length ? iconURL : nil;
    entry.repositoryLabel = repository.label;
    entry.bundledNameList = @[];
    entry.installedNameList = @[];
    entry.languageList = languages ?: @[];
    NSMutableArray<NSString *> *languageTags = [NSMutableArray array];
    for (NSString *language in languages) {
        [languageTags addObject:[NSString stringWithFormat:@"(%@)", language]];
    }
    // The extension is an Android APK: listed for browsing only on iOS.
    entry.summary = [NSString stringWithFormat:@"Keiyoushi %@ · %lu source(s)%@%@%@%@",
                     versionName.length ? versionName : @"extension",
                     (unsigned long)sourceCount,
                     languageTags.count ? [@" · " stringByAppendingString:[languageTags componentsJoinedByString:@" "]] : @"",
                     extensionLib.length ? [NSString stringWithFormat:@" · ext-lib %@", extensionLib] : @"",
                     nsfw ? @" · NSFW" : @"",
                     @" · JVM JAR"];
    return entry;
}

- (NSArray<YKExtensionEntry *> *)keiyoushiEntriesFromJSONArray:(NSArray *)array
                                                    repository:(YKRepository *)repository {
    NSMutableArray<YKExtensionEntry *> *entries = [NSMutableArray array];
    for (NSDictionary *item in array) {
        if (![item isKindOfClass:[NSDictionary class]]) { continue; }
        NSDictionary *resources = [item[@"resources"] isKindOfClass:[NSDictionary class]] ? item[@"resources"] : nil;
        NSString *jarURL = [resources[@"jarUrl"] isKindOfClass:[NSString class]] ? resources[@"jarUrl"] : @"";
        NSString *iconURL = [resources[@"iconUrl"] isKindOfClass:[NSString class]] ? resources[@"iconUrl"] : @"";
        NSString *name = [item[@"name"] isKindOfClass:[NSString class]] ? item[@"name"] : @"";
        NSString *packageName = [item[@"packageName"] isKindOfClass:[NSString class]] ? item[@"packageName"]
            : ([item[@"pkg"] isKindOfClass:[NSString class]] ? item[@"pkg"] : @"");
        NSString *versionName = [item[@"versionName"] isKindOfClass:[NSString class]] ? item[@"versionName"]
            : ([item[@"version"] isKindOfClass:[NSString class]] ? item[@"version"] : @"");
        NSString *extensionLib = [item[@"extensionLib"] isKindOfClass:[NSString class]] ? item[@"extensionLib"] : @"";
        BOOL nsfw = [item[@"nsfw"] isKindOfClass:[NSNumber class]] && [item[@"nsfw"] boolValue];
        NSString *warning = [item[@"contentWarning"] isKindOfClass:[NSString class]] ? item[@"contentWarning"] : @"";
        if ([warning containsString:@"NSFW"] || [warning containsString:@"MIXED"]) { nsfw = YES; }
        NSMutableArray<NSString *> *languages = [NSMutableArray array];
        NSArray *sources = [item[@"sources"] isKindOfClass:[NSArray class]] ? item[@"sources"] : @[];
        if (sources.count == 0 && [item[@"lang"] isKindOfClass:[NSString class]]) {
            [languages addObject:item[@"lang"]];
        }
        for (NSDictionary *source in sources) {
            if (![source isKindOfClass:[NSDictionary class]]) { continue; }
            NSString *language = [source[@"language"] isKindOfClass:[NSString class]] ? source[@"language"]
                : ([source[@"lang"] isKindOfClass:[NSString class]] ? source[@"lang"] : @"");
            if (language.length) { [languages addObject:language]; }
        }
        YKExtensionEntry *entry = [self keiyoushiEntryWithName:name
                                                   packageName:packageName
                                                   versionName:versionName
                                                  extensionLib:extensionLib
                                                          nsfw:nsfw
                                                     languages:[self distinctLowercase:languages]
                                                    sourceCount:sources.count
                                                         jarURL:jarURL
                                                        iconURL:iconURL
                                                    repository:repository];
        if (entry) { [entries addObject:entry]; }
    }
    return entries;
}

- (NSArray<NSString *> *)distinctLowercase:(NSArray<NSString *> *)values {
    NSMutableOrderedSet<NSString *> *set = [NSMutableOrderedSet orderedSet];
    for (NSString *value in values) {
        if (![value isKindOfClass:[NSString class]]) { continue; }
        NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (trimmed.length) { [set addObject:trimmed]; }
    }
    return set.array;
}

- (NSArray<YKExtensionEntry *> *)keiyoushiEntriesFromProtobuf:(NSData *)data
                                                   repository:(YKRepository *)repository {
    if (!data.length) { return nil; }
    NSMutableArray<NSData *> *extensionDatas = [NSMutableArray array];
    YKProtoReader *reader = [[YKProtoReader alloc] initWithData:data];
    while ([reader hasMore]) {
        uint64_t tag = [reader varint];
        uint64_t field = tag >> 3;
        uint64_t wire = tag & 7;
        if (wire == 2) {
            NSData *value = [reader bytes];
            if (field == 101) {
                YKProtoReader *list = [[YKProtoReader alloc] initWithData:value];
                while ([list hasMore]) {
                    uint64_t t = [list varint];
                    uint64_t f = t >> 3;
                    uint64_t w = t & 7;
                    if (w == 2 && f == 1) { [extensionDatas addObject:[list bytes]]; }
                    else if (w == 0) { [list varint]; }
                    else if (w == 1) { [list skip:8]; }
                    else if (w == 5) { [list skip:4]; }
                    else { break; }
                }
            }
        } else if (wire == 0) { [reader varint]; }
        else if (wire == 1) { [reader skip:8]; }
        else if (wire == 5) { [reader skip:4]; }
        else { break; }
    }
    if (extensionDatas.count == 0) { return nil; }

    NSMutableArray<YKExtensionEntry *> *entries = [NSMutableArray array];
    for (NSData *extensionData in extensionDatas) {
        YKExtensionEntry *entry = [self keiyoushiEntryFromProtobufExtension:extensionData repository:repository];
        if (entry) { [entries addObject:entry]; }
    }
    return entries;
}

- (YKExtensionEntry *)keiyoushiEntryFromProtobufExtension:(NSData *)data
                                               repository:(YKRepository *)repository {
    NSString *name = @"", *packageName = @"", *versionName = @"", *extensionLib = @"";
    NSString *jarURL = @"", *iconURL = @"";
    BOOL nsfw = NO;
    NSMutableArray<NSString *> *languages = [NSMutableArray array];
    NSUInteger sourceCount = 0;
    YKProtoReader *reader = [[YKProtoReader alloc] initWithData:data];
    while ([reader hasMore]) {
        uint64_t tag = [reader varint];
        uint64_t field = tag >> 3;
        uint64_t wire = tag & 7;
        if (wire == 2) {
            NSData *value = [reader bytes];
            switch (field) {
                case 1: name = YKUTF8String(value); break;
                case 2: packageName = YKUTF8String(value); break;
                case 3: { // resources: apkUrl (1), iconUrl (2), jarUrl (501)
                    YKProtoReader *resources = [[YKProtoReader alloc] initWithData:value];
                    while ([resources hasMore]) {
                        uint64_t rt = [resources varint];
                        uint64_t rf = rt >> 3;
                        uint64_t rw = rt & 7;
                        if (rw == 2) {
                            NSData *rv = [resources bytes];
                            if (rf == 2) { iconURL = YKUTF8String(rv); }
                            else if (rf == 501) { jarURL = YKUTF8String(rv); }
                        } else if (rw == 0) { [resources varint]; }
                        else if (rw == 1) { [resources skip:8]; }
                        else if (rw == 5) { [resources skip:4]; }
                        else { break; }
                    }
                    break;
                }
                case 4: extensionLib = YKUTF8String(value); break;
                case 6: versionName = YKUTF8String(value); break;
                case 8: {
                    sourceCount++;
                    YKProtoReader *source = [[YKProtoReader alloc] initWithData:value];
                    while ([source hasMore]) {
                        uint64_t st = [source varint];
                        uint64_t sf = st >> 3;
                        uint64_t sw = st & 7;
                        if (sw == 2) {
                            NSData *sv = [source bytes];
                            if (sf == 3) {
                                NSString *language = YKUTF8String(sv);
                                if (language.length) { [languages addObject:language]; }
                            }
                        } else if (sw == 0) { [source varint]; }
                        else if (sw == 1) { [source skip:8]; }
                        else if (sw == 5) { [source skip:4]; }
                        else { break; }
                    }
                    break;
                }
                default: break;
            }
        } else if (wire == 0) {
            uint64_t value = [reader varint];
            if (field == 7) { nsfw = (value == 2 || value == 3); }
        } else if (wire == 1) { [reader skip:8]; }
        else if (wire == 5) { [reader skip:4]; }
        else { break; }
    }
    if (!name.length) { return nil; }
    return [self keiyoushiEntryWithName:name
                            packageName:packageName
                            versionName:versionName
                           extensionLib:extensionLib
                                   nsfw:nsfw
                              languages:[self distinctLowercase:languages]
                             sourceCount:sourceCount
                                  jarURL:jarURL
                                 iconURL:iconURL
                             repository:repository];
}

#pragma mark - Tags and the disabled marker

+ (NSString *)untaggedTag {
    return @"notags";
}

+ (NSArray<NSString *> *)languageTagsFromSummary:(NSString *)summary {
    if (!summary.length) { return @[]; }
    NSRegularExpression *regex = [NSRegularExpression
        regularExpressionWithPattern:@"\\(([A-Za-z]{2,3})\\)" options:0 error:nil];
    NSMutableArray<NSString *> *tags = [NSMutableArray array];
    for (NSTextCheckingResult *match in [regex matchesInString:summary options:0
                                                        range:NSMakeRange(0, summary.length)]) {
        NSString *tag = [[summary substringWithRange:[match rangeAtIndex:1]] lowercaseString];
        if (tag.length && ![tags containsObject:tag]) { [tags addObject:tag]; }
    }
    return tags;
}

- (NSString *)markerPath {
    return [[YKServerManager shared].pluginsDirectory
            stringByAppendingPathComponent:@".tanoshi-disabled"];
}

- (NSString *)normalizedMarkerName:(NSString *)name {
    NSString *value = name;
    NSRange dot = [name rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location != NSNotFound && dot.location > 0) {
        value = [name substringToIndex:dot.location];
    }
    value = value.lowercaseString;
    if ([value hasPrefix:@"lib"]) { value = [value substringFromIndex:3]; }
    return [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

- (NSSet<NSString *> *)disabledNames {
    NSString *contents = [NSString stringWithContentsOfFile:self.markerPath
                                                  encoding:NSUTF8StringEncoding error:nil];
    NSMutableSet<NSString *> *names = [NSMutableSet set];
    for (NSString *line in [contents componentsSeparatedByCharactersInSet:
                            NSCharacterSet.newlineCharacterSet]) {
        NSString *trimmed = [line stringByTrimmingCharactersInSet:
                             NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (trimmed.length) { [names addObject:trimmed]; }
    }
    return names;
}

- (void)setEntryEnabled:(YKExtensionEntry *)entry
                enabled:(BOOL)enabled
             completion:(void (^)(NSString *_Nullable))completion {
    NSMutableSet<NSString *> *names = [[self disabledNames] mutableCopy];
    NSString *key = [self normalizedMarkerName:entry.name];
    if (enabled) { [names removeObject:key]; } else { [names addObject:key]; }
    NSString *contents = [[names.allObjects sortedArrayUsingSelector:@selector(compare:)]
                          componentsJoinedByString:@"\n"];
    if (contents.length) { contents = [contents stringByAppendingString:@"\n"]; }
    NSError *error = nil;
    if (![contents writeToFile:self.markerPath atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        completion(error.localizedDescription ?: @"could not write the disabled marker");
        return;
    }
    entry.disabled = !enabled;
    [self reloadOrRestart];
    completion(nil);
}

- (void)removeEntriesNamed:(NSArray<NSString *> *)names
                completion:(void (^)(NSUInteger, NSUInteger))completion {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableDictionary<NSString *, NSString *> *manifest =
        [NSMutableDictionary dictionaryWithDictionary:[self installManifest]];
    NSUInteger removed = 0, failed = 0;
    for (NSString *name in names) {
        NSString *target = [[YKServerManager shared].pluginsDirectory
                            stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"%@.dylib", name]];
        NSError *error = nil;
        if ([fm removeItemAtPath:target error:&error] || error.code == NSFileNoSuchFileError) {
            if ([fm fileExistsAtPath:target]) { failed++; } else { removed++; }
            [manifest removeObjectForKey:name];
        } else {
            failed++;
        }
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest
                                                   options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:self.manifestPath atomically:YES];
    if (removed > 0) { [self reloadOrRestart]; }
    completion(removed, failed);
}

#pragma mark - Installed-copy manifest

/// The catalog hash each installed dylib was downloaded from. Keyed by the
/// installed file name (<source>.dylib). Kept in the server data directory.
- (NSString *)manifestPath {
    return [[YKServerManager shared].dataDirectory stringByAppendingPathComponent:@"installed_sources.json"];
}

- (NSDictionary<NSString *, NSString *> *)installManifest {
    NSData *data = [NSData dataWithContentsOfFile:self.manifestPath];
    if (!data) { return @{}; }
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [object isKindOfClass:[NSDictionary class]] ? object : @{};
}

- (void)recordInstalledEntry:(YKExtensionEntry *)entry {
    if (!entry.name.length || !entry.iosSHA256.length) { return; }
    NSMutableDictionary<NSString *, NSString *> *manifest =
        [NSMutableDictionary dictionaryWithDictionary:[self installManifest]];
    if ([manifest[entry.name] isEqualToString:entry.iosSHA256]) { return; }
    manifest[entry.name] = entry.iosSHA256;
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest
                                                   options:NSJSONWritingPrettyPrinted
                                                     error:nil];
    [data writeToFile:self.manifestPath atomically:YES];
}

/// Asks the running server to re-scan the plugins directory; restarts it when
/// the request fails (server not running), like the Android app does.
- (void)reloadOrRestart {
    [[YKServerManager shared] reloadExtensionsWithCompletion:^(BOOL ok) {
        if (!ok) { [[YKServerManager shared] restart]; }
    }];
}

#pragma mark - Install

- (void)installEntry:(YKExtensionEntry *)entry
            progress:(void (^)(double))progress
          completion:(void (^)(NSString *_Nullable))completion {
    [self fetchAndStoreEntry:entry progress:progress completion:^(NSString *error) {
        if (!error) { [self reloadOrRestart]; }
        completion(error);
    }];
}

/// Downloads, verifies, signs and writes the entry without restarting the
/// server (used by both the single install and the batch install).
- (void)fetchAndStoreEntry:(YKExtensionEntry *)entry
                  progress:(void (^)(double))progress
                completion:(void (^)(NSString *_Nullable))completion {
    if (!entry.hasIOSBuild) {
        completion(@"This repository has no iOS build for that source (Android .so only)");
        return;
    }
    NSString *urlString = entry.iosURL;
    if (![self isAllowedURLString:urlString]) {
        completion(@"The catalog uses an invalid download URL");
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:60];
    [request setValue:@"Yakushi-iOS" forHTTPHeaderField:@"User-Agent"];
    if (progress) { progress(0.0); }

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(error.localizedDescription); });
            return;
        }
        NSInteger status = [(NSHTTPURLResponse *)response statusCode];
        if (status < 200 || status > 299) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion([NSString stringWithFormat:@"Download failed (HTTP %ld)", (long)status]);
            });
            return;
        }
        NSString *failure = [self validateAndStoreData:data forEntry:entry];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(failure); });
    }];
    [task resume];
}

- (NSString *)sha256OfFile:(NSString *)path {
    NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
    return data.length ? [self sha256OfData:data] : @"";
}

- (NSString *)sha256OfData:(NSData *)data {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) { [hex appendFormat:@"%02x", digest[i]]; }
    return hex;
}

- (NSString *)validateAndStoreData:(NSData *)data forEntry:(YKExtensionEntry *)entry {
    if (data.length < YKMinimumPluginBytes) {
        return [NSString stringWithFormat:@"The download is too small to be an extension (%lu bytes)",
                (unsigned long)data.length];
    }
    if (entry.iosSize > 0 && llabs((long long)data.length - entry.iosSize) > 4096) {
        return [NSString stringWithFormat:@"Size mismatch (expected %lld bytes, got %lu)",
                entry.iosSize, (unsigned long)data.length];
    }
    if (entry.iosSHA256.length) {
        NSString *actual = [self sha256OfData:data];
        NSLog(@"Yakushi: %@ checksum expected=%@ actual=%@", entry.name, entry.iosSHA256, actual);
        if ([actual caseInsensitiveCompare:entry.iosSHA256] != NSOrderedSame) {
            return @"Checksum mismatch — the download was corrupted or tampered with";
        }
    }
    // Mach-O magic: 0xfeedfacf (arm64) or 0xcafebabe (fat).
    if (data.length < 8) { return @"The download is not a Mach-O binary"; }
    uint32_t magicLE = 0;
    [data getBytes:&magicLE range:NSMakeRange(0, 4)];
    uint32_t magicBE = CFSwapInt32BigToHost(magicLE);
    if (magicLE != 0xfeedfacf && magicBE != 0xcafebabe && magicLE != 0xfeedface) {
        return @"The downloaded file is not an iOS extension build (expected a Mach-O dylib)";
    }

    NSString *plugins = [YKServerManager shared].pluginsDirectory;
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:plugins withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *partPath = [plugins stringByAppendingPathComponent:
                          [NSString stringWithFormat:@".%@.dylib.part", entry.name]];
    NSString *targetPath = [plugins stringByAppendingPathComponent:
                            [NSString stringWithFormat:@"%@.dylib", entry.name]];
    if (![data writeToFile:partPath atomically:YES]) {
        return @"Could not write the extension into the plugins directory";
    }
    chmod(partPath.fileSystemRepresentation, 0755);

    NSString *signError = [self signMachOPath:partPath];
    if (signError) {
        [[NSFileManager defaultManager] removeItemAtPath:partPath error:nil];
        return signError;
    }

    [fm removeItemAtPath:targetPath error:nil];
    NSError *moveError = nil;
    if (![fm moveItemAtPath:partPath toPath:targetPath error:&moveError]) {
        return moveError.localizedDescription ?: @"Could not install the extension";
    }
    chmod(targetPath.fileSystemRepresentation, 0755);
    [self recordInstalledEntry:entry];
    NSLog(@"Yakushi: installed extension %@ (%lu bytes)", entry.name, (unsigned long)data.length);
    return nil;
}

/// Ad-hoc signs the downloaded dylib with the device's ldid so dyld accepts it.
- (NSString *)signMachOPath:(NSString *)path {
    NSArray *candidates = @[@"/var/jb/usr/bin/ldid", @"/usr/bin/ldid", @"/usr/local/bin/ldid"];
    NSString *ldid = nil;
    for (NSString *candidate in candidates) {
        if ([[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) { ldid = candidate; break; }
    }
    if (!ldid) {
        return @"ldid is not available on this device; cannot sign the extension";
    }
    char *argv[] = { (char *)ldid.fileSystemRepresentation, (char *)"-S", (char *)path.fileSystemRepresentation, NULL };
    pid_t pid = 0;
    int rc = posix_spawn(&pid, ldid.fileSystemRepresentation, NULL, NULL, argv, environ);
    if (rc != 0) {
        return [NSString stringWithFormat:@"Could not run ldid (posix_spawn %d)", rc];
    }
    int status = 0;
    waitpid(pid, &status, 0);
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        return [NSString stringWithFormat:@"ldid failed (exit %d)", WIFEXITED(status) ? WEXITSTATUS(status) : -1];
    }
    return nil;
}

- (void)installSourceNamed:(NSString *)name
           repositoryInput:(NSString *)repositoryInput
                completion:(void (^)(NSString *_Nullable))completion {
    YKRepository *repository = self.mutableRepositories.firstObject;
    void (^useRepository)(YKRepository *) = ^(YKRepository *repo) {
        [self loadCatalogForRepository:repo completion:^(NSArray<YKExtensionEntry *> *entries, NSString *error) {
            if (!entries) {
                completion(error ?: @"Could not load the repository");
                return;
            }
            YKExtensionEntry *match = nil;
            for (YKExtensionEntry *entry in entries) {
                if ([entry.name caseInsensitiveCompare:name] == NSOrderedSame) { match = entry; break; }
            }
            if (!match) {
                completion([NSString stringWithFormat:@"No source named “%@” in that repository", name]);
                return;
            }
            [self installEntry:match progress:nil completion:completion];
        }];
    };

    if (!repositoryInput.length) {
        useRepository(repository);
        return;
    }
    [self addRepositoryFromInput:repositoryInput completion:^(YKRepository *added, NSString *error) {
        if (!added) {
            completion(error ?: @"Could not add the repository");
            return;
        }
        useRepository(added);
    }];
}

- (void)installSourcesMatchingNames:(NSArray<NSString *> *)names
                         completion:(void (^)(NSString *_Nullable))completion {
    if (!names.count) {
        completion(nil);
        return;
    }
    YKRepository *repository = self.mutableRepositories.firstObject;
    [self loadCatalogForRepository:repository completion:^(NSArray<YKExtensionEntry *> *entries, NSString *error) {
        if (!entries) {
            completion(error ?: @"could not load the extension catalog");
            return;
        }
        NSMutableArray<YKExtensionEntry *> *matched = [NSMutableArray array];
        for (NSString *wanted in names) {
            for (YKExtensionEntry *entry in entries) {
                if (!entry.hasIOSBuild) { continue; }
                if ([entry.name caseInsensitiveCompare:wanted] == NSOrderedSame ||
                    [entry.displayName caseInsensitiveCompare:wanted] == NSOrderedSame) {
                    if (![matched containsObject:entry]) { [matched addObject:entry]; }
                    break;
                }
            }
        }
        NSLog(@"Yakushi: %lu of %lu missing sources found in the catalog",
              (unsigned long)matched.count, (unsigned long)names.count);
        [self installEntries:matched index:0 installed:0 completion:completion];
    }];
}

- (void)installEntries:(NSArray<YKExtensionEntry *> *)entries
                 index:(NSUInteger)index
             installed:(NSUInteger)installed
            completion:(void (^)(NSString *_Nullable))completion {
    if (index >= entries.count) {
        if (installed > 0) { [self reloadOrRestart]; }
        completion(nil);
        return;
    }
    YKExtensionEntry *entry = entries[index];
    [self fetchAndStoreEntry:entry progress:nil completion:^(NSString *error) {
        if (error) {
            NSLog(@"Yakushi: could not install %@: %@", entry.name, error);
        } else {
            NSLog(@"Yakushi: installed missing source %@", entry.name);
        }
        [self installEntries:entries index:index + 1 installed:installed + (error ? 0 : 1) completion:completion];
    }];
}

- (void)installEntries:(NSArray<YKExtensionEntry *> *)entries
            completion:(void (^)(NSUInteger installed, NSUInteger failed))completion {
    if (!entries.count) { completion(0, 0); return; }
    [self installEntryList:entries index:0 installed:0 failed:0 completion:completion];
}

- (void)installEntries:(NSArray<YKExtensionEntry *> *)entries
              progress:(void (^)(NSUInteger, NSUInteger, NSString *))progress
            completion:(void (^)(NSUInteger, NSUInteger))completion {
    if (!entries.count) { completion(0, 0); return; }
    [self installEntryListWithProgress:entries index:0 installed:0 failed:0
                              progress:progress completion:completion];
}

- (void)installEntryListWithProgress:(NSArray<YKExtensionEntry *> *)entries
                               index:(NSUInteger)index
                           installed:(NSUInteger)installed
                              failed:(NSUInteger)failed
                            progress:(void (^)(NSUInteger, NSUInteger, NSString *))progress
                          completion:(void (^)(NSUInteger, NSUInteger))completion {
    if (index >= entries.count) {
        if (installed > 0) { [self reloadOrRestart]; }
        completion(installed, failed);
        return;
    }
    YKExtensionEntry *entry = entries[index];
    if (progress) { progress(index + 1, entries.count, entry.displayName ?: entry.name); }
    [self fetchAndStoreEntry:entry progress:nil completion:^(NSString *error) {
        if (error) { NSLog(@"Yakushi: could not install %@: %@", entry.name, error); }
        else { NSLog(@"Yakushi: installed source %@", entry.name); }
        [self installEntryListWithProgress:entries index:index + 1
                                 installed:installed + (error ? 0 : 1)
                                    failed:failed + (error ? 1 : 0)
                                  progress:progress completion:completion];
    }];
}

- (void)installEntryList:(NSArray<YKExtensionEntry *> *)entries
                   index:(NSUInteger)index
               installed:(NSUInteger)installed
                  failed:(NSUInteger)failed
              completion:(void (^)(NSUInteger installed, NSUInteger failed))completion {
    if (index >= entries.count) {
        if (installed > 0) { [self reloadOrRestart]; }
        completion(installed, failed);
        return;
    }
    YKExtensionEntry *entry = entries[index];
    [self fetchAndStoreEntry:entry progress:nil completion:^(NSString *error) {
        if (error) { NSLog(@"Yakushi: could not update %@: %@", entry.name, error); }
        else { NSLog(@"Yakushi: updated source %@", entry.name); }
        [self installEntryList:entries index:index + 1
                     installed:installed + (error ? 0 : 1)
                        failed:failed + (error ? 1 : 0)
                    completion:completion];
    }];
}

- (void)uninstallEntries:(NSArray<YKExtensionEntry *> *)entries
              completion:(void (^)(NSUInteger, NSUInteger))completion {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableSet<NSString *> *disabled = [[self disabledNames] mutableCopy];
    NSMutableDictionary<NSString *, NSString *> *manifest =
        [NSMutableDictionary dictionaryWithDictionary:[self installManifest]];
    NSUInteger removed = 0, disabledCount = 0;
    for (YKExtensionEntry *entry in entries) {
        if (entry.installed) {
            NSString *target = [[YKServerManager shared].pluginsDirectory
                                stringByAppendingPathComponent:
                                [NSString stringWithFormat:@"%@.dylib", entry.name]];
            NSError *error = nil;
            if ([fm removeItemAtPath:target error:&error] || error.code == NSFileNoSuchFileError) {
                removed++;
                [manifest removeObjectForKey:entry.name];
            }
        }
        if (entry.bundled) {
            NSString *key = [self normalizedMarkerName:entry.name];
            if (![disabled containsObject:key]) {
                [disabled addObject:key];
                disabledCount++;
            }
        }
    }
    NSString *contents = [[disabled.allObjects sortedArrayUsingSelector:@selector(compare:)]
                          componentsJoinedByString:@"\n"];
    if (contents.length) { contents = [contents stringByAppendingString:@"\n"]; }
    [contents writeToFile:self.markerPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest
                                                   options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:self.manifestPath atomically:YES];
    if (removed > 0 || disabledCount > 0) { [self reloadOrRestart]; }
    completion(removed, disabledCount);
}

- (void)removeEntryNamed:(NSString *)name completion:(void (^)(NSString *_Nullable))completion {
    NSString *target = [[YKServerManager shared].pluginsDirectory
                        stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.dylib", name]];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] removeItemAtPath:target error:&error] &&
        error.code != NSFileNoSuchFileError) {
        completion(error.localizedDescription);
        return;
    }
    NSMutableDictionary<NSString *, NSString *> *manifest =
        [NSMutableDictionary dictionaryWithDictionary:[self installManifest]];
    if (manifest[name]) {
        [manifest removeObjectForKey:name];
        NSData *data = [NSJSONSerialization dataWithJSONObject:manifest options:NSJSONWritingPrettyPrinted error:nil];
        [data writeToFile:self.manifestPath atomically:YES];
    }
    [self reloadOrRestart];
    completion(nil);
}

@end
