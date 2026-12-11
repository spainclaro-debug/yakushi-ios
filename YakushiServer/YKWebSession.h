#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^YKBackupResultBlock)(BOOL success, NSString *message);

/// Runs backup/restore against the live web UI from native code: it uses the
/// web UI's own session (token in localStorage) and GraphQL API, so the result
/// is exactly what the Backup and Restore screen produces.
///
/// The web UI's buttons keep working through `window.TanoshiApp`; these helpers
/// back the deep links and the Settings screen, and make it possible to restore
/// the most recent backup without going through the Files picker.
@interface YKWebSession : NSObject

+ (instancetype)shared;

/// The app's only web view; set by the root controller.
@property (nonatomic, weak, nullable) WKWebView *webView;

/// Directory holding the backups written by `window.TanoshiApp.saveBackup`.
@property (nonatomic, readonly) NSString *backupsDirectory;

/// Newest backup file in `backupsDirectory`, if any.
- (nullable NSString *)latestBackupPath;

/// Exports a backup through the web UI's GraphQL session and stores it in
/// `backupsDirectory`.
- (void)saveBackupWithCompletion:(YKBackupResultBlock)completion;

/// Restores `path` (or the newest backup when nil) through the web UI's
/// GraphQL session.
- (void)restoreBackupAtPath:(nullable NSString *)path completion:(YKBackupResultBlock)completion;

@end

NS_ASSUME_NONNULL_END
