#import <Foundation/Foundation.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Native side of `window.TanoshiApp`, the bridge the Yakushi web UI uses for
/// things a WKWebView cannot do on its own: saving a backup file and installing
/// the sources a restored backup needs.
///
/// The web UI expects **synchronous** return values (`saveBackup` returns
/// `"OK|<path>"` or `"ERROR|<message>"`), so the bridge is transported through
/// `window.prompt`, which WKWebView answers synchronously from
/// `runJavaScriptTextInputPanelWithPrompt:`.
@interface YKWebAppBridge : NSObject

/// Script that defines `window.TanoshiApp`; install it at document start.
+ (WKUserScript *)userScript;

/// Handles a `yakushi:<command>` prompt. Returns the value JavaScript sees.
- (NSString *)handleCommand:(NSString *)command payload:(nullable NSString *)payload;

/// Directory backups are written to.
@property (nonatomic, readonly) NSString *backupsDirectory;

@end

NS_ASSUME_NONNULL_END
