#import "YKKeiyoushiBridge.h"
#import "YKJVM.h"
#import "YKServerManager.h"

#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

static NSString *const YKBridgeManifestName = @"keiyoushi-bridge.json";

@interface YKKeiyoushiBridge ()
@property (nonatomic, assign, readwrite) NSInteger port;
@property (nonatomic, assign, readwrite, getter=isRunning) BOOL running;
@property (nonatomic, assign) int listenFD;
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *sourcesById;
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *sourceList;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *extensions;
@end

@implementation YKKeiyoushiBridge

+ (instancetype)shared {
    static YKKeiyoushiBridge *instance;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ instance = [[YKKeiyoushiBridge alloc] init]; });
    return instance;
}

- (instancetype)init {
    if ((self = [super init])) {
        _listenFD = -1;
        _queue = dispatch_queue_create("dev.spainclaro.yakushi.keiyoushi-bridge", DISPATCH_QUEUE_CONCURRENT);
        _sourcesById = [NSMutableDictionary dictionary];
        _sourceList = [NSMutableArray array];
        _extensions = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSString *)jarsDirectory {
    return [[YKServerManager shared].dataDirectory stringByAppendingPathComponent:@"keiyoushi"];
}

- (NSString *)manifestPath {
    return [[YKServerManager shared].pluginsDirectory
            stringByAppendingPathComponent:YKBridgeManifestName];
}

#pragma mark - Lifecycle

- (BOOL)start {
    @synchronized (self) {
        if (self.running) { return YES; }
        if (![[YKJVM shared] startWithError:nil]) {
            NSLog(@"Yakushi: keiyoushi bridge not started (JVM unavailable)");
            return NO;
        }
        [NSFileManager.defaultManager createDirectoryAtPath:self.jarsDirectory
                               withIntermediateDirectories:YES attributes:nil error:nil];
        [self buildRegistry];
        if (![self startListener]) { return NO; }
        [self writeManifest];
        self.running = YES;
        NSLog(@"Yakushi: keiyoushi bridge listening on 127.0.0.1:%ld (%lu source(s))",
              (long)self.port, (unsigned long)self.sourceList.count);
        if (self.sourceList.count > 0) {
            [[YKServerManager shared] reloadExtensionsWithCompletion:nil];
        }
    }
    return YES;
}

- (void)reload {
    dispatch_async(self.queue, ^{
        [self buildRegistry];
        [self writeManifest];
        [[YKServerManager shared] reloadExtensionsWithCompletion:nil];
    });
}

- (void)installJarAtPath:(NSString *)sourceJarPath completion:(void (^)(NSString *))completion {
    NSError *error = nil;
    [NSFileManager.defaultManager createDirectoryAtPath:self.jarsDirectory
                           withIntermediateDirectories:YES attributes:nil error:&error];
    NSString *destination = [self.jarsDirectory
                             stringByAppendingPathComponent:sourceJarPath.lastPathComponent];
    if (!error) {
        [NSFileManager.defaultManager removeItemAtPath:destination error:nil];
        error = nil;
        [NSFileManager.defaultManager copyItemAtPath:sourceJarPath toPath:destination error:&error];
    }
    if (error) { completion(error.localizedDescription); return; }
    dispatch_async(self.queue, ^{
        [self buildRegistry];
        [self writeManifest];
        [[YKServerManager shared] reloadExtensionsWithCompletion:^(BOOL ok) {
            completion(ok ? nil : @"The server did not reload");
        }];
    });
}

- (void)writeManifest {
    if (self.port == 0) { return; }
    NSDictionary *manifest = @{@"port": @(self.port)};
    NSData *data = [NSJSONSerialization dataWithJSONObject:manifest options:0 error:nil];
    [data writeToFile:self.manifestPath atomically:YES];
}

#pragma mark - JVM registry

- (void)buildRegistry {
    @synchronized (self) {
    NSMutableArray<NSString *> *jars = [NSMutableArray array];
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:self.jarsDirectory error:nil]
                            sortedArrayUsingSelector:@selector(compare:)]) {
        if ([name.pathExtension caseInsensitiveCompare:@"jar"] == NSOrderedSame) { [jars addObject:name]; }
    }
    NSMutableDictionary<NSString *, NSDictionary *> *extensions = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSDictionary *> *sourcesById = [NSMutableDictionary dictionary];
    NSMutableArray<NSDictionary *> *sourceList = [NSMutableArray array];
    NSMutableSet<NSString *> *wantedIds = [NSMutableSet set];

    for (NSString *name in jars) {
        NSString *jarPath = [self.jarsDirectory stringByAppendingPathComponent:name];
        NSDictionary *inspect = [[YKJVM shared] dispatchOperation:@"inspectExtension"
                                                       arguments:@{@"jarPath": jarPath}
                                                           error:nil];
        if (![inspect[@"success"] boolValue]) {
            NSLog(@"Yakushi: could not inspect keiyoushi jar %@: %@", name, inspect[@"error"]);
            continue;
        }
        NSString *packageName = inspect[@"packageName"] ?: name;
        NSString *extensionId = packageName;
        NSString *entryClass = inspect[@"entryClass"] ?: inspect[@"result"];
        NSDictionary *load = [[YKJVM shared] dispatchOperation:@"loadExtension"
                                                     arguments:@{@"extensionId": extensionId,
                                                                 @"jarPath": jarPath,
                                                                 @"entryClass": entryClass ?: @""}
                                                         error:nil];
        if (![load[@"success"] boolValue]) {
            NSLog(@"Yakushi: could not load keiyoushi jar %@: %@", name, load[@"error"]);
            continue;
        }
        NSDictionary *metadata = @{
            @"jarPath": jarPath,
            @"name": inspect[@"name"] ?: packageName,
            @"version": inspect[@"version"] ?: @"",
            @"nsfw": inspect[@"nsfw"] ?: @"false",
            @"entryClass": entryClass ?: @"",
            @"packageName": packageName,
        };
        extensions[extensionId] = metadata;
        [wantedIds addObject:extensionId];

        NSDictionary *response = [[YKJVM shared] dispatchOperation:@"listSources"
                                                         arguments:@{@"extensionId": extensionId}
                                                             error:nil];
        if (![response[@"success"] boolValue]) {
            NSLog(@"Yakushi: listSources failed for %@: %@", packageName, response[@"error"]);
            continue;
        }
        NSData *resultData = [(response[@"result"] ?: @"[]") dataUsingEncoding:NSUTF8StringEncoding];
        id parsed = [NSJSONSerialization JSONObjectWithData:resultData options:0 error:nil];
        if (![parsed isKindOfClass:[NSArray class]]) { continue; }
        for (NSDictionary *descriptor in parsed) {
            if (![descriptor isKindOfClass:[NSDictionary class]]) { continue; }
            NSString *identifier = [descriptor[@"id"] description];
            if (!identifier.length) { continue; }
            NSDictionary *source = @{
                @"id": identifier,
                @"name": descriptor[@"name"] ?: @"",
                @"lang": descriptor[@"lang"] ?: @"all",
                @"url": descriptor[@"baseURL"] ?: descriptor[@"homeURL"] ?: @"",
                @"supportsLatest": descriptor[@"supportsLatest"] ?: @NO,
                @"extensionId": extensionId,
                @"extensionName": metadata[@"name"],
                @"packageName": packageName,
                @"version": metadata[@"version"],
                @"versionCode": inspect[@"versionCode"] ?: @"",
                @"nsfw": @([metadata[@"nsfw"] isEqualToString:@"true"]),
                @"icon": @"",
            };
            sourcesById[identifier] = source;
            [sourceList addObject:source];
        }
    }

    for (NSString *existingId in self.extensions.allKeys) {
        if ([wantedIds containsObject:existingId]) { continue; }
        [[YKJVM shared] dispatchOperation:@"unloadExtension" arguments:@{@"extensionId": existingId} error:nil];
    }
    self.extensions = extensions;
    self.sourcesById = sourcesById;
    self.sourceList = sourceList;
    NSLog(@"Yakushi: keiyoushi registry: %lu extension(s), %lu source(s)",
          (unsigned long)extensions.count, (unsigned long)sourceList.count);
    }
}

- (void)installJarFromURL:(NSString *)jarURL
              packageName:(NSString *)packageName
                  version:(NSString *)version
               completion:(void (^)(NSString *))completion {
    NSURL *url = [NSURL URLWithString:jarURL ?: @""];
    if (!url || !packageName.length) { completion(@"invalid install request"); return; }
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]]
            ? ((NSHTTPURLResponse *)response).statusCode : 200;
        if (error || !data.length || status < 200 || status > 299) {
            completion(error.localizedDescription ?: @"could not download the extension JAR");
            return;
        }
        NSString *temp = [NSTemporaryDirectory()
                          stringByAppendingPathComponent:[packageName stringByAppendingString:@".jar"]];
        [data writeToFile:temp atomically:YES];
        [self installJarAtPath:temp completion:^(NSString *installError) {
            if (installError) { completion(installError); return; }
            [self recordInstalledVersion:version forPackage:packageName];
            completion(nil);
        }];
    }];
    [task resume];
}

#pragma mark - Bulk operations

- (void)installJarsFromURLs:(NSArray<NSDictionary<NSString *, NSString *> *> *)items
                   progress:(void (^)(NSUInteger, NSUInteger, NSString *))progress
                 completion:(void (^)(NSUInteger, NSUInteger))completion {
    if (!items.count) { completion(0, 0); return; }
    [NSFileManager.defaultManager createDirectoryAtPath:self.jarsDirectory
                           withIntermediateDirectories:YES attributes:nil error:nil];
    dispatch_async(self.queue, ^{
        NSUInteger installed = 0, failed = 0;
        for (NSUInteger index = 0; index < items.count; index++) {
            NSDictionary<NSString *, NSString *> *item = items[index];
            NSString *name = item[@"name"] ?: item[@"packageName"] ?: @"";
            if (progress) { progress(index + 1, items.count, name); }
            NSString *jarURL = item[@"jarURL"];
            NSString *packageName = item[@"packageName"];
            if (!jarURL.length || !packageName.length) { failed++; continue; }
            NSData *data = [self downloadData:jarURL];
            if (!data.length) { failed++; continue; }
            NSString *destination = [self.jarsDirectory
                                    stringByAppendingPathComponent:[packageName stringByAppendingString:@".jar"]];
            if (![data writeToFile:destination atomically:YES]) { failed++; continue; }
            [self recordInstalledVersion:item[@"version"] forPackage:packageName];
            installed++;
        }
        [self buildRegistry];
        [self writeManifest];
        [[YKServerManager shared] reloadExtensionsWithCompletion:nil];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(installed, failed); });
        }
    });
}

- (void)removePackages:(NSArray<NSString *> *)packageNames
            completion:(void (^)(NSUInteger))completion {
    dispatch_async(self.queue, ^{
        NSUInteger removed = 0;
        for (NSString *packageName in packageNames) {
            NSString *path = [self jarPathForPackage:packageName];
            if (path && [NSFileManager.defaultManager removeItemAtPath:path error:nil]) { removed++; }
            [self forgetInstalledPackage:packageName];
        }
        [self buildRegistry];
        [self writeManifest];
        [[YKServerManager shared] reloadExtensionsWithCompletion:nil];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(removed); });
        }
    });
}

/// Blocking download used by the bulk installer (runs on the bridge queue).
- (NSData *)downloadData:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { return nil; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                          cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                      timeoutInterval:120];
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *data = nil;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request
        completionHandler:^(NSData *responseData, NSURLResponse *response, NSError *error) {
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]]
            ? ((NSHTTPURLResponse *)response).statusCode : 200;
        if (!error && status >= 200 && status <= 299) { data = responseData; }
        dispatch_semaphore_signal(semaphore);
    }];
    [task resume];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_SEC));
    return data;
}

#pragma mark - Installed version records

- (NSString *)versionsPath {
    return [self.jarsDirectory stringByAppendingPathComponent:@"installed.json"];
}

- (NSDictionary<NSString *, NSString *> *)installedVersions {
    NSData *data = [NSData dataWithContentsOfFile:self.versionsPath];
    if (!data) { return @{}; }
    id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [parsed isKindOfClass:[NSDictionary class]] ? parsed : @{};
}

- (void)writeInstalledVersions:(NSDictionary<NSString *, NSString *> *)versions {
    NSData *data = [NSJSONSerialization dataWithJSONObject:versions
                                                   options:NSJSONWritingPrettyPrinted error:nil];
    [data writeToFile:self.versionsPath atomically:YES];
}

- (void)recordInstalledVersion:(NSString *)version forPackage:(NSString *)packageName {
    if (!packageName.length) { return; }
    NSMutableDictionary *versions = [self.installedVersions mutableCopy];
    versions[packageName] = version ?: @"";
    [self writeInstalledVersions:versions];
}

- (void)forgetInstalledPackage:(NSString *)packageName {
    if (!packageName.length) { return; }
    NSMutableDictionary *versions = [self.installedVersions mutableCopy];
    [versions removeObjectForKey:packageName];
    [self writeInstalledVersions:versions];
}

- (NSString *)jarPathForPackage:(NSString *)packageName {
    if (!packageName.length) { return nil; }
    NSString *path = [self.jarsDirectory
                      stringByAppendingPathComponent:[packageName stringByAppendingString:@".jar"]];
    return [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
}

#pragma mark - Listener

- (BOOL)startListener {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) { return NO; }
    int yes = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);
    struct sockaddr_in address;
    memset(&address, 0, sizeof address);
    address.sin_family = AF_INET;
    address.sin_port = 0;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&address, sizeof address) != 0 ||
        listen(fd, 16) != 0) {
        close(fd);
        return NO;
    }
    socklen_t length = sizeof address;
    if (getsockname(fd, (struct sockaddr *)&address, &length) != 0) { close(fd); return NO; }
    self.listenFD = fd;
    self.port = ntohs(address.sin_port);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (;;) {
            int client = accept(fd, NULL, NULL);
            if (client < 0) {
                if (errno == EINTR) { continue; }
                break;
            }
            dispatch_async(self.queue, ^{
                [self handleClient:client];
                close(client);
            });
        }
    });
    return YES;
}

#pragma mark - HTTP

static NSData *YKHeaderTerminator(void) {
    static NSData *terminator;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ terminator = [@"\r\n\r\n" dataUsingEncoding:NSUTF8StringEncoding]; });
    return terminator;
}

- (BOOL)readRequest:(int)fd method:(NSString **)method path:(NSString **)path body:(NSData **)body {
    NSMutableData *buffer = [NSMutableData data];
    uint8_t chunk[16384];
    NSRange headerRange = NSMakeRange(NSNotFound, 0);
    while (buffer.length < 1024 * 1024) {
        headerRange = [buffer rangeOfData:YKHeaderTerminator()
                                  options:0 range:NSMakeRange(0, buffer.length)];
        if (headerRange.location != NSNotFound) { break; }
        ssize_t count = read(fd, chunk, sizeof chunk);
        if (count <= 0) { return NO; }
        [buffer appendBytes:chunk length:(NSUInteger)count];
    }
    if (headerRange.location == NSNotFound) { return NO; }
    NSData *headData = [buffer subdataWithRange:NSMakeRange(0, headerRange.location)];
    NSString *head = [[NSString alloc] initWithData:headData encoding:NSUTF8StringEncoding];
    NSArray<NSString *> *lines = [head componentsSeparatedByString:@"\r\n"];
    if (lines.count == 0) { return NO; }
    NSArray<NSString *> *requestLine = [lines.firstObject componentsSeparatedByString:@" "];
    if (requestLine.count < 2) { return NO; }
    *method = requestLine[0];
    *path = requestLine[1];
    NSUInteger contentLength = 0;
    for (NSUInteger index = 1; index < lines.count; index++) {
        NSRange colon = [lines[index] rangeOfString:@":"];
        if (colon.location == NSNotFound) { continue; }
        NSString *key = [[lines[index] substringToIndex:colon.location]
                         stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
        if ([key isEqualToString:@"content-length"]) {
            contentLength = (NSUInteger)[[lines[index] substringFromIndex:colon.location + 1]
                                         integerValue];
        }
    }
    NSUInteger bodyStart = headerRange.location + headerRange.length;
    NSMutableData *remaining = [NSMutableData dataWithData:[buffer subdataWithRange:
                                                           NSMakeRange(bodyStart, buffer.length - bodyStart)]];
    while (remaining.length < contentLength) {
        ssize_t count = read(fd, chunk, sizeof chunk);
        if (count <= 0) { break; }
        [remaining appendBytes:chunk length:(NSUInteger)count];
    }
    *body = contentLength > 0 ? [remaining subdataWithRange:NSMakeRange(0, MIN(contentLength, remaining.length))] : [NSData data];
    return YES;
}

static void YKWriteAll(int fd, const void *bytes, size_t length) {
    const uint8_t *pointer = bytes;
    while (length > 0) {
        ssize_t written = write(fd, pointer, length);
        if (written <= 0) { break; }
        pointer += written;
        length -= (size_t)written;
    }
}

- (void)respond:(int)fd status:(int)status contentType:(NSString *)contentType body:(NSData *)body {
    NSString *header = [NSString stringWithFormat:
                        @"HTTP/1.1 %d %@\r\nContent-Type: %@\r\nContent-Length: %lu\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n",
                        status, status == 200 ? @"OK" : @"Error", contentType, (unsigned long)body.length];
    NSData *headerData = [header dataUsingEncoding:NSUTF8StringEncoding];
    YKWriteAll(fd, headerData.bytes, headerData.length);
    YKWriteAll(fd, body.bytes, body.length);
}

- (void)respondJSON:(int)fd status:(int)status object:(id)object {
    NSData *data = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil] ?: [NSData data];
    [self respond:fd status:status contentType:@"application/json" body:data];
}

- (void)handleClient:(int)fd {
    NSString *method = nil; NSString *path = nil; NSData *body = nil;
    if (![self readRequest:fd method:&method path:&path body:&body]) { return; }
    NSDictionary *payload = nil;
    if (body.length) {
        id parsed = [NSJSONSerialization JSONObjectWithData:body options:0 error:nil];
        if ([parsed isKindOfClass:[NSDictionary class]]) { payload = parsed; }
    }
    path = [path componentsSeparatedByString:@"?"].firstObject;

    if ([path isEqualToString:@"/health"]) {
        [self respondJSON:fd status:200 object:@{@"ok": @YES, @"sources": @(self.sourceList.count)}];
        return;
    }
    if ([path isEqualToString:@"/sources"] && [method isEqualToString:@"GET"]) {
        [self respondJSON:fd status:200 object:@{@"sources": self.sourceList}];
        return;
    }
    if ([path isEqualToString:@"/reload"]) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ [self reload]; });
        [self respondJSON:fd status:200 object:@{@"ok": @YES}];
        return;
    }

    NSString *sourceId = [payload[@"sourceId"] description];
    NSDictionary *source = sourceId.length ? self.sourcesById[sourceId] : nil;
    if (!source) {
        [self respondJSON:fd status:200 object:@{@"success": @NO, @"result": NSNull.null,
                                                  @"error": @"unknown source"}];
        return;
    }
    NSString *extensionId = source[@"extensionId"];

    if ([path isEqualToString:@"/image"]) {
        [self handleImage:fd payload:payload source:source extensionId:extensionId];
        return;
    }

    NSMutableDictionary *request = [NSMutableDictionary dictionaryWithObject:extensionId forKey:@"extensionId"];
    request[@"sourceId"] = sourceId;
    if ([path isEqualToString:@"/popular"] || [path isEqualToString:@"/latest"] || [path isEqualToString:@"/search"]) {
        request[@"operation"] = [path isEqualToString:@"/popular"] ? @"getPopularManga"
            : ([path isEqualToString:@"/latest"] ? @"getLatestUpdates" : @"searchManga");
        request[@"argument"] = [payload[@"page"] description] ?: @"1";
        if ([path isEqualToString:@"/search"]) { request[@"query"] = payload[@"query"] ?: @""; }
    } else if ([path isEqualToString:@"/manga"] || [path isEqualToString:@"/chapters"]) {
        request[@"operation"] = @"getMangaUpdate";
        request[@"mangaURL"] = payload[@"url"] ?: @"";
        request[@"mangaTitle"] = payload[@"title"] ?: @"";
        if (payload[@"memo"]) { request[@"mangaMemo"] = payload[@"memo"]; }
    } else if ([path isEqualToString:@"/pages"]) {
        request[@"operation"] = @"getPageList";
        request[@"chapterURL"] = payload[@"url"] ?: @"";
        request[@"chapterName"] = payload[@"name"] ?: @"";
        if (payload[@"memo"]) { request[@"chapterMemo"] = payload[@"memo"]; }
    } else {
        [self respondJSON:fd status:404 object:@{@"success": @NO, @"error": @"unknown endpoint"}];
        return;
    }
    NSData *requestData = [NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    NSString *requestJSON = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
    NSString *response = [[YKJVM shared] dispatchJSON:requestJSON error:nil];
    NSData *responseData = [(response ?: @"{\"success\":false,\"error\":\"no response\"}") dataUsingEncoding:NSUTF8StringEncoding];
    [self respond:fd status:200 contentType:@"application/json" body:responseData];
}

- (void)handleImage:(int)fd payload:(NSDictionary *)payload source:(NSDictionary *)source extensionId:(NSString *)extensionId {
    NSMutableDictionary *request = [NSMutableDictionary dictionary];
    request[@"operation"] = @"getImageRequest";
    request[@"extensionId"] = extensionId;
    request[@"sourceId"] = [payload[@"sourceId"] description];
    NSString *imageURL = [payload[@"imageURL"] isKindOfClass:[NSString class]] ? payload[@"imageURL"] : nil;
    NSString *pageURL = [payload[@"pageURL"] isKindOfClass:[NSString class]] ? payload[@"pageURL"] : nil;
    if (imageURL.length) { request[@"imageURL"] = imageURL; }
    if (pageURL.length) { request[@"pageURL"] = pageURL; }
    NSData *requestData = [NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
    NSString *requestJSON = [[NSString alloc] initWithData:requestData encoding:NSUTF8StringEncoding];
    NSString *responseJSON = [[YKJVM shared] dispatchJSON:requestJSON error:nil];
    NSDictionary *envelope = responseJSON
        ? [NSJSONSerialization JSONObjectWithData:[responseJSON dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (![envelope[@"success"] boolValue]) {
        [self respondJSON:fd status:200 object:@{@"success": @NO, @"error": envelope[@"error"] ?: @"image request failed"}];
        return;
    }
    NSData *resultData = [(envelope[@"result"] ?: @"{}") dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *imageRequest = [NSJSONSerialization JSONObjectWithData:resultData options:0 error:nil];
    NSString *urlString = imageRequest[@"url"];
    NSDictionary<NSString *, NSString *> *headers = imageRequest[@"headers"] ?: @{};
    NSLog(@"Yakushi: keiyoushi image url=%@ headers=%lu", urlString, (unsigned long)headers.count);
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    if (!url) {
        [self respondJSON:fd status:200 object:@{@"success": @NO, @"error": @"invalid image url"}];
        return;
    }
    NSMutableURLRequest *fetch = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:60];
    for (NSString *key in headers) {
        if ([key.lowercaseString isEqualToString:@"host"] || [key.lowercaseString isEqualToString:@"content-length"]) { continue; }
        [fetch setValue:headers[key] forHTTPHeaderField:key];
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *imageData = nil;
    __block NSString *contentType = nil;
    NSURLSessionDataTask *imageTask = [[NSURLSession sharedSession] dataTaskWithRequest:fetch completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        imageData = data;
        if ([r isKindOfClass:[NSHTTPURLResponse class]]) {
            contentType = ((NSHTTPURLResponse *)r).allHeaderFields[@"Content-Type"];
            if (((NSHTTPURLResponse *)r).statusCode != 200) {
                NSLog(@"Yakushi: keiyoushi image HTTP %ld", (long)((NSHTTPURLResponse *)r).statusCode);
            }
        }
        if (e) { NSLog(@"Yakushi: keiyoushi image error %@", e.localizedDescription); }
        dispatch_semaphore_signal(semaphore);
    }];
    [imageTask resume];
    dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 90 * NSEC_PER_SEC));
    if (!imageData.length) {
        [self respondJSON:fd status:200 object:@{@"success": @NO, @"error": @"image download failed"}];
        return;
    }
    [self respond:fd status:200 contentType:contentType ?: @"application/octet-stream" body:imageData];
}

@end
