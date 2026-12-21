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
- (void)installKeiyoushiNamed:(NSString *)name;
- (void)presentSourcesTab:(NSInteger)tab;
- (void)saveBackupNow;
- (void)openRestorePicker;
- (void)restoreLatestBackupNow;
- (void)presentSourcesWithRepositoryInput:(nullable NSString *)input;
- (void)presentSourcesWithRepositoryInput:(nullable NSString *)input tab:(NSInteger)tab;
- (void)installSourceNamed:(NSString *)name repositoryInput:(nullable NSString *)input;
/// Updates every installed source whose catalog build differs (deep link / Update all).
- (void)updateAllSources;
/// Turns the web UI's Performance Mode profile on/off (deep link).
- (void)setPerformanceMode:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
