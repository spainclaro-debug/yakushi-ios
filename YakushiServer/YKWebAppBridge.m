#import "YKWebAppBridge.h"
#import <UIKit/UIKit.h>
#import "YKServerManager.h"
#import "YKExtensionCatalog.h"
#import "YKPerformance.h"

static NSString *const YKCommandPrefix = @"yakushi:";

@interface YKWebAppBridge ()
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableString *> *pendingSaves;
@end

@implementation YKWebAppBridge

- (instancetype)init {
    if ((self = [super init])) {
        _pendingSaves = [NSMutableDictionary dictionary];
    }
    return self;
}

+ (WKUserScript *)userScript {
    // The web UI expects synchronous results, so every call goes through
    // window.prompt. Payloads are split into ~256 KB chunks to keep a single
    // prompt string small regardless of how big the backup / export is.
    static NSString *const script =
        @"(function(){\n"
         "  if (window.TanoshiApp) { return; }\n"
         "  var CHUNK = 256 * 1024;\n"
         "  function call(method, payload) {\n"
         "    try {\n"
         "      var result = window.prompt('yakushi:' + method, payload);\n"
         "      return result === null ? '' : String(result);\n"
         "    } catch (error) { return 'ERROR|' + error; }\n"
         "  }\n"
         "  function sendChunks(method, meta, data) {\n"
         "    var id = String(Date.now()) + '-' + Math.random().toString(36).slice(2);\n"
         "    var total = data.length;\n"
         "    for (var offset = 0; offset < total; offset += CHUNK) {\n"
         "      var end = Math.min(offset + CHUNK, total);\n"
         "      var payload = {id: id, offset: offset, total: total,\n"
         "                     last: end >= total, chunk: data.substring(offset, end)};\n"
         "      for (var key in meta) { payload[key] = meta[key]; }\n"
         "      var result = call(method, JSON.stringify(payload));\n"
         "      if (result.indexOf('ERROR|') === 0) { return result; }\n"
         "      if (end >= total) { return result; }\n"
         "    }\n"
         "    return 'ERROR|nothing to save';\n"
         "  }\n"
         "  window.TanoshiApp = {\n"
         "    // Returns 'OK|<path>' or 'ERROR|<message>' synchronously.\n"
         "    saveBackup: function(name, json) { return sendChunks('saveBackupChunk', {name: name}, json); },\n"
         "    saveFile: function(name, mime, base64) {\n"
         "      return sendChunks('saveFileChunk', {name: name, mime: mime}, base64);\n"
         "    },\n"
         "    installExtensions: function(payload) { call('installExtensions', payload); return 'OK'; },\n"
         "    // Performance Mode / Auto theme follow the real device appearance.\n"
         "    isSystemDark: function() { return call('isSystemDark', '') === '1'; }\n"
         "  };\n"
         "  // Report Performance Mode changes to the app so it can adjust its own\n"
         "  // scheduling priority and memory limit (the web UI toggles a body class).\n"
         "  var perfReported = null;\n"
         "  function reportPerformance() {\n"
         "    try {\n"
         "      var on = !!(document.body && document.body.classList.contains('performance-mode'));\n"
         "      if (on !== perfReported) { perfReported = on; call('setPerformanceMode', on ? '1' : '0'); }\n"
         "    } catch (error) {}\n"
         "  }\n"
         "  function watchPerformance() {\n"
         "    // Let the wasm apply its saved profile first, then report the settled\n"
         "    // state and follow any later toggles.\n"
         "    setTimeout(function () {\n"
         "      reportPerformance();\n"
         "      setInterval(reportPerformance, 400);\n"
         "    }, 1500);\n"
         "  }\n"
         "  if (document.readyState === 'complete') { watchPerformance(); }\n"
         "  else { window.addEventListener('load', watchPerformance); }\n"
         "})();\n";
    return [[WKUserScript alloc] initWithSource:script
                                 injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                              forMainFrameOnly:YES];
}

/// The real device appearance (not an app-forced style): Performance Mode and /// the Auto theme use this to pick light/dark, exactly like the Android bridge.
- (BOOL)systemIsDark {
    if (@available(iOS 13.0, *)) {
        return UIScreen.mainScreen.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return NO;
}

- (NSString *)backupsDirectory {
    return [[YKServerManager shared].dataDirectory stringByAppendingPathComponent:@"backups"];
}

- (NSString *)exportsDirectory {
    return [[YKServerManager shared].dataDirectory stringByAppendingPathComponent:@"exports"];
}

- (NSString *)handleCommand:(NSString *)command payload:(NSString *)payload {
    if ([command isEqualToString:@"saveBackupChunk"] || [command isEqualToString:@"saveBackup"]) {
        return [self handleChunk:payload kind:@"backup"];
    }
    if ([command isEqualToString:@"saveFileChunk"] || [command isEqualToString:@"saveFile"]) {
        return [self handleChunk:payload kind:@"file"];
    }
    if ([command isEqualToString:@"installExtensions"]) {
        [self installExtensionsWithPayload:payload];
        return @"OK";
    }
    if ([command isEqualToString:@"isSystemDark"]) {
        return [self systemIsDark] ? @"1" : @"0";
    }
    if ([command isEqualToString:@"setPerformanceMode"]) {
        [YKPerformance setEnabled:[payload isEqualToString:@"1"]];
        return @"OK";
    }
    return [NSString stringWithFormat:@"ERROR|unknown command %@", command];
}

#pragma mark - Saving

- (NSString *)sanitizedFileName:(NSString *)name fallback:(NSString *)fallback {
    NSString *base = [name lastPathComponent];
    base = [base stringByReplacingOccurrencesOfString:@".." withString:@"_"];
    if (!base.length) { base = fallback; }
    return base;
}

- (NSDictionary *)jsonObjectFromPayload:(NSString *)payload {
    if (!payload.length) { return nil; }
    NSData *data = [payload dataUsingEncoding:NSUTF8StringEncoding];
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [object isKindOfClass:[NSDictionary class]] ? object : nil;
}

- (NSString *)handleChunk:(NSString *)payload kind:(NSString *)kind {
    NSDictionary *object = [self jsonObjectFromPayload:payload];
    NSString *name = [object[@"name"] isKindOfClass:[NSString class]] ? object[@"name"] : nil;
    NSString *id_ = [object[@"id"] isKindOfClass:[NSString class]] ? object[@"id"] : nil;
    NSString *chunk = [object[@"chunk"] isKindOfClass:[NSString class]] ? object[@"chunk"] : nil;
    BOOL last = [object[@"last"] isKindOfClass:[NSNumber class]] ? [object[@"last"] boolValue] : YES;
    if (!id_) {
        // Single-shot fallback (no id): treat as one final chunk.
        id_ = [NSString stringWithFormat:@"single-%p", object];
    }
    if (!chunk.length && last) {
        return @"ERROR|the backup was empty";
    }

    NSMutableString *buffer = self.pendingSaves[id_];
    if (!buffer) {
        buffer = [NSMutableString string];
        self.pendingSaves[id_] = buffer;
    }
    if (chunk.length) { [buffer appendString:chunk]; }
    if (!last) { return @"OK|"; }

    [self.pendingSaves removeObjectForKey:id_];
    NSString *fileName = [self sanitizedFileName:name fallback:@"tanoshi-backup.json"];
    if ([kind isEqualToString:@"backup"]) {
        if (![fileName.pathExtension.lowercaseString isEqualToString:@"json"]) {
            fileName = [fileName stringByAppendingPathExtension:@"json"];
        }
        return [self writeString:buffer fileName:fileName directory:self.backupsDirectory label:@"backup"];
    }
    return [self writeBase64:buffer fileName:fileName];
}

- (NSString *)writeString:(NSString *)contents fileName:(NSString *)fileName directory:(NSString *)directory label:(NSString *)label {
    if (![[NSFileManager defaultManager] createDirectoryAtPath:directory
                                    withIntermediateDirectories:YES attributes:nil error:nil]) {
        return [NSString stringWithFormat:@"ERROR|could not create the %@ directory", label];
    }
    NSString *path = [directory stringByAppendingPathComponent:fileName];
    NSError *error = nil;
    if (![contents writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:&error]) {
        return [NSString stringWithFormat:@"ERROR|%@", error.localizedDescription ?: @"could not write the file"];
    }
    NSLog(@"Yakushi: %@ saved to %@ (%lu bytes)", label, path, (unsigned long)contents.length);
    return [@"OK|" stringByAppendingString:path];
}

- (NSString *)writeBase64:(NSString *)encoded fileName:(NSString *)fileName {
    NSData *data = [[NSData alloc] initWithBase64EncodedString:encoded
                                                       options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!data.length) { return @"ERROR|the exported file was empty"; }
    if (![[NSFileManager defaultManager] createDirectoryAtPath:self.exportsDirectory
                                    withIntermediateDirectories:YES attributes:nil error:nil]) {
        return @"ERROR|could not create the exports directory";
    }
    NSString *path = [self.exportsDirectory stringByAppendingPathComponent:fileName];
    NSError *error = nil;
    if (![data writeToFile:path options:NSDataWritingAtomic error:&error]) {
        return [NSString stringWithFormat:@"ERROR|%@", error.localizedDescription ?: @"could not write the file"];
    }
    NSLog(@"Yakushi: export saved to %@ (%lu bytes)", path, (unsigned long)data.length);
    return [@"OK|" stringByAppendingString:path];
}

#pragma mark - Missing sources

/// The restore flow sends `[{"id":…,"name":"MangaDex"}, …]` for the sources the
/// backup references but the server does not have installed. They are looked up
/// in the extension catalog, installed and the server is restarted once so the
/// web UI's poll sees them.
- (void)installExtensionsWithPayload:(NSString *)payload {
    NSData *data = [payload dataUsingEncoding:NSUTF8StringEncoding];
    id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![object isKindOfClass:[NSArray class]]) {
        NSLog(@"Yakushi: installExtensions got an unexpected payload");
        return;
    }
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (id item in (NSArray *)object) {
        if ([item isKindOfClass:[NSDictionary class]]) {
            NSString *name = item[@"name"];
            if ([name isKindOfClass:[NSString class]] && name.length) { [names addObject:name]; }
        } else if ([item isKindOfClass:[NSString class]]) {
            [names addObject:item];
        }
    }
    NSLog(@"Yakushi: installing missing sources: %@", names);
    if (!names.count) { return; }
    [[YKExtensionCatalog shared] installSourcesMatchingNames:names completion:^(NSString *error) {
        if (error) { NSLog(@"Yakushi: could not install missing sources: %@", error); }
    }];
}

@end
