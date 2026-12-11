#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Full-screen browser for the locally hosted Yakushi web UI, plus the
/// floating server button that opens the control sheet.
@interface YKRootViewController : UIViewController

@property (nonatomic, strong, readonly) WKWebView *webView;

- (void)reloadWebContent;
- (void)presentServerSheet;
- (void)presentSources;
- (void)saveBackupNow;
- (void)openRestorePicker;
- (void)restoreLatestBackupNow;
- (void)presentSourcesWithRepositoryInput:(nullable NSString *)input;
- (void)installSourceNamed:(NSString *)name repositoryInput:(nullable NSString *)input;

@end

NS_ASSUME_NONNULL_END
