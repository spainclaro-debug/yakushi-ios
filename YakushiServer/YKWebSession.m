#import "YKWebSession.h"
#import "YKServerManager.h"

@implementation YKWebSession

+ (instancetype)shared {
    static YKWebSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[YKWebSession alloc] init]; });
    return shared;
}

- (NSString *)backupsDirectory {
    return [[YKServerManager shared].dataDirectory stringByAppendingPathComponent:@"backups"];
}

- (NSString *)latestBackupPath {
    NSArray<NSString *> *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:self.backupsDirectory
                                                                                    error:nil];
    NSString *newest = nil;
    NSDate *newestDate = nil;
    for (NSString *file in files) {
        if (![file.pathExtension.lowercaseString isEqualToString:@"json"]) { continue; }
        NSString *path = [self.backupsDirectory stringByAppendingPathComponent:file];
        NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
        NSDate *date = attributes.fileModificationDate;
        if (!newest || [date compare:newestDate] == NSOrderedDescending) {
            newest = path;
            newestDate = date;
        }
    }
    return newest;
}

#pragma mark - Export

- (void)saveBackupWithCompletion:(YKBackupResultBlock)completion {
    NSString *script =
        @"const token = localStorage.getItem('token');"
         "if (!token) { return 'ERROR|Sign in on this device first'; }"
         "const response = await fetch('/graphql', {"
         "  method: 'POST',"
         "  headers: {'content-type': 'application/json', 'authorization': 'Bearer ' + token},"
         "  body: JSON.stringify({query: 'query { exportBackup }'})"
         "});"
         "const body = await response.json();"
         "if (!body.data || !body.data.exportBackup) {"
         "  return 'ERROR|' + (body.errors ? JSON.stringify(body.errors) : 'the server returned no backup');"
         "}"
         "const name = 'tanoshi-backup-' + new Date().toISOString().slice(0, 10) + '.json';"
         "return window.TanoshiApp.saveBackup(name, body.data.exportBackup);";
    [self runScript:script arguments:@{} completion:completion];
}

#pragma mark - Restore

- (void)restoreBackupAtPath:(NSString *)path completion:(YKBackupResultBlock)completion {
    NSString *chosen = path.length ? path : [self latestBackupPath];
    if (!chosen.length) {
        completion(NO, @"No backup file found. Save one first, or pick a .json backup with “Choose Backup File”.");
        return;
    }
    NSError *error = nil;
    NSString *json = [NSString stringWithContentsOfFile:chosen encoding:NSUTF8StringEncoding error:&error];
    if (!json.length) {
        completion(NO, [NSString stringWithFormat:@"Could not read %@: %@", chosen.lastPathComponent,
                        error.localizedDescription ?: @"empty file"]);
        return;
    }

    NSString *script =
        @"const token = localStorage.getItem('token');"
         "if (!token) { return 'ERROR|Sign in on this device first'; }"
         "const response = await fetch('/graphql', {"
         "  method: 'POST',"
         "  headers: {'content-type': 'application/json', 'authorization': 'Bearer ' + token},"
         "  body: JSON.stringify({"
         "    query: 'mutation($d: String!) { restoreBackup(data: $d) { imported historyRestored skipped missingSources { name } errors } }',"
         "    variables: {d: backupData}"
         "  })"
         "});"
         "const body = await response.json();"
         "if (!body.data || !body.data.restoreBackup) {"
         "  return 'ERROR|' + (body.errors ? JSON.stringify(body.errors) : 'the server rejected the backup');"
         "}"
         "const r = body.data.restoreBackup;"
         "const missing = (r.missingSources || []).map(s => s.name).join(', ');"
         "let message = 'Imported ' + r.imported + ' titles, restored ' + r.historyRestored + ' history entries';"
         "if (r.skipped) { message += ', skipped ' + r.skipped; }"
         "if (missing) { message += '. Missing sources: ' + missing; }"
         "if (r.errors && r.errors.length) { message += '. ' + r.errors.slice(0, 3).join(' · '); }"
         "return 'OK|' + message;";
    [self runScript:script arguments:@{@"backupData": json} completion:completion];
}

#pragma mark - JS

- (void)runScript:(NSString *)script arguments:(NSDictionary *)arguments completion:(YKBackupResultBlock)completion {
    WKWebView *webView = self.webView;
    if (!webView) {
        completion(NO, @"The web UI is not loaded yet");
        return;
    }
    void (^finish)(NSString *) = ^(NSString *raw) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([raw hasPrefix:@"OK|"]) {
                completion(YES, [raw substringFromIndex:3]);
            } else if ([raw hasPrefix:@"ERROR|"]) {
                completion(NO, [raw substringFromIndex:6]);
            } else {
                completion(NO, raw.length ? raw : @"Unknown error");
            }
        });
    };
    [webView callAsyncJavaScript:script arguments:arguments inFrame:nil inContentWorld:WKContentWorld.pageWorld
               completionHandler:^(id result, NSError *error) {
        if (error) { finish([@"ERROR|" stringByAppendingString:error.localizedDescription]); return; }
        finish([result isKindOfClass:[NSString class]] ? result : @"ERROR|the server returned no result");
    }];
}

@end
