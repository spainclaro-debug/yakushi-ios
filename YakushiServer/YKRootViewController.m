#import "YKRootViewController.h"
#import "YKKeiyoushiBridge.h"
#import "YKServerManager.h"
#import "YKServerViewController.h"
#import "YKExtensionsViewController.h"
#import "YKExtensionCatalog.h"
#import "YKWebAppBridge.h"
#import "YKWebSession.h"
#import "YKTheme.h"
#import "YKPerformance.h"

@interface YKRootViewController () <WKNavigationDelegate, WKUIDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong, readwrite) WKWebView *webView;
@property (nonatomic, strong) UIView *statusOverlay;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *serverButton;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, assign) BOOL hasLoadedOnce;
@property (nonatomic, assign) BOOL pageIsLight;
@property (nonatomic, strong) YKWebAppBridge *appBridge;
@property (nonatomic, copy, nullable) void (^openPanelCompletion)(NSArray<NSURL *> *_Nullable URLs);
@property (nonatomic, assign) BOOL pendingRestoreClick;
@end

@implementation YKRootViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = YKColorBackground();

    self.appBridge = [[YKWebAppBridge alloc] init];

    WKWebViewConfiguration *configuration = [[WKWebViewConfiguration alloc] init];
    [configuration.userContentController addUserScript:[YKWebAppBridge userScript]];
    configuration.allowsInlineMediaPlayback = YES;
    configuration.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    configuration.suppressesIncrementalRendering = NO;
    configuration.websiteDataStore = [WKWebsiteDataStore defaultDataStore];
    if (@available(iOS 14.0, *)) {
        configuration.defaultWebpagePreferences.allowsContentJavaScript = YES;
    }

    WKWebView *webView = [[WKWebView alloc] initWithFrame:self.view.bounds configuration:configuration];
    webView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    webView.navigationDelegate = self;
    webView.UIDelegate = self;
    webView.allowsBackForwardNavigationGestures = YES;
    webView.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAutomatic;
    webView.backgroundColor = YKColorBackground();
    webView.scrollView.backgroundColor = YKColorBackground();
    webView.opaque = NO;
    if (@available(iOS 16.4, *)) {
        webView.inspectable = YES;
    }
    [self.view addSubview:webView];
    self.webView = webView;
    [YKWebSession shared].webView = webView;

    self.pageIsLight = YES;
    [self buildOverlay];
    [self buildProgressView];
    [self buildServerButton];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(serverStateChanged)
                                                 name:YKServerStateDidChangeNotification
                                               object:nil];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    YKServerManager *manager = [YKServerManager shared];
    if (manager.isRunning) {
        if (!self.hasLoadedOnce) { [self reloadWebContent]; }
    } else {
        [self showOverlayWithText:@"Starting Yakushi server…" spinner:YES];
        [manager start];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI

- (void)buildOverlay {
    UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    overlay.backgroundColor = YKColorBackground();

    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spinner.color = YKColorAccent();
    spinner.translatesAutoresizingMaskIntoConstraints = NO;

    UILabel *label = [[UILabel alloc] init];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.textColor = YKColorSecondaryText();
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    label.textAlignment = NSTextAlignmentCenter;
    label.numberOfLines = 0;

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"Yakushi";
    title.textColor = YKColorPrimaryText();
    title.font = [UIFont systemFontOfSize:34 weight:UIFontWeightBold];
    title.textAlignment = NSTextAlignmentCenter;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, spinner, label]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 16;

    [overlay addSubview:stack];
    [self.view addSubview:overlay];

    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:overlay.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:overlay.centerYAnchor constant:-24],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:overlay.leadingAnchor constant:32],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:overlay.trailingAnchor constant:-32],
    ]];

    self.statusOverlay = overlay;
    self.spinner = spinner;
    self.statusLabel = label;
}

- (void)buildProgressView {
    UIProgressView *progress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    progress.translatesAutoresizingMaskIntoConstraints = NO;
    progress.progressTintColor = YKColorAccent();
    progress.trackTintColor = UIColor.clearColor;
    progress.hidden = YES;
    [self.view addSubview:progress];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [progress.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [progress.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [progress.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [progress.heightAnchor constraintEqualToConstant:2],
    ]];
    self.progressView = progress;
}

- (void)buildServerButton {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.layer.cornerRadius = 23;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    button.clipsToBounds = YES;
    [button addTarget:self action:@selector(openServerSheet) forControlEvents:UIControlEventTouchUpInside];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    blur.userInteractionEnabled = NO;
    blur.translatesAutoresizingMaskIntoConstraints = NO;
    [button addSubview:blur];

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"server.rack"]];
    icon.tintColor = UIColor.labelColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    icon.userInteractionEnabled = NO;
    icon.translatesAutoresizingMaskIntoConstraints = NO;
    [button addSubview:icon];

    [NSLayoutConstraint activateConstraints:@[
        [blur.topAnchor constraintEqualToAnchor:button.topAnchor],
        [blur.leadingAnchor constraintEqualToAnchor:button.leadingAnchor],
        [blur.trailingAnchor constraintEqualToAnchor:button.trailingAnchor],
        [blur.bottomAnchor constraintEqualToAnchor:button.bottomAnchor],
        [icon.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
        [icon.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
        [icon.widthAnchor constraintEqualToConstant:20],
        [icon.heightAnchor constraintEqualToConstant:20],
    ]];

    UIView *border = [[UIView alloc] init];
    border.userInteractionEnabled = NO;
    border.translatesAutoresizingMaskIntoConstraints = NO;
    border.layer.cornerRadius = 23;
    border.layer.cornerCurve = kCACornerCurveContinuous;
    border.layer.borderWidth = 0.5;
    border.layer.borderColor = [UIColor colorWithWhite:0.5 alpha:0.35].CGColor;
    [self.view addSubview:button];
    [button addSubview:border];
    [NSLayoutConstraint activateConstraints:@[
        [border.topAnchor constraintEqualToAnchor:button.topAnchor],
        [border.leadingAnchor constraintEqualToAnchor:button.leadingAnchor],
        [border.trailingAnchor constraintEqualToAnchor:button.trailingAnchor],
        [border.bottomAnchor constraintEqualToAnchor:button.bottomAnchor],
    ]];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [button.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [button.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [button.widthAnchor constraintEqualToConstant:46],
        [button.heightAnchor constraintEqualToConstant:46],
    ]];
    self.serverButton = button;
}

- (void)showOverlayWithText:(NSString *)text spinner:(BOOL)showSpinner {
    self.statusLabel.text = text;
    self.statusOverlay.hidden = NO;
    if (showSpinner) { [self.spinner startAnimating]; } else { [self.spinner stopAnimating]; }
}

- (void)hideOverlay {
    self.statusOverlay.hidden = YES;
    [self.spinner stopAnimating];
}

#pragma mark - Server lifecycle

- (void)serverStateChanged {
    YKServerManager *manager = [YKServerManager shared];
    switch (manager.state) {
        case YKServerStateRunning:
            [self hideOverlay];
            // Reload after every (re)start: extensions installed or removed
            // from the Sources screen only exist on the server side.
            [self reloadWebContent];
            break;
        case YKServerStateStarting:
            [self showOverlayWithText:@"Starting Yakushi server…" spinner:YES];
            break;
        case YKServerStateFailed:
            [self showOverlayWithText:@"The server stopped unexpectedly.\nTap the server button to restart it."
                               spinner:NO];
            break;
        case YKServerStateStopped:
            [self showOverlayWithText:@"Server stopped.\nTap the server button to start it." spinner:NO];
            break;
    }
}

- (void)reloadWebContent {
    YKServerManager *manager = [YKServerManager shared];
    if (!manager.isRunning) { return; }
    self.hasLoadedOnce = YES;
    NSURL *url = [NSURL URLWithString:manager.serverURL];
    NSURLRequest *request = [NSURLRequest requestWithURL:url
                                             cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                         timeoutInterval:30];
    [self.webView loadRequest:request];
}

#pragma mark - Backup shortcut

/// Exports a backup through the web UI's session and bridge (same path as the
/// web UI's "Save Backup" button) and reports where the file went.
- (void)saveBackupNow {
    __weak typeof(self) weakSelf = self;
    [[YKWebSession shared] saveBackupWithCompletion:^(BOOL success, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showBackupAlertWithTitle:(success ? @"Backup saved" : @"Backup failed") message:message];
        });
    }];
}

/// Restores the newest backup in the app's backups directory (no file picker).
- (void)restoreLatestBackupNow {
    NSString *latest = [[YKWebSession shared] latestBackupPath];
    if (!latest.length) {
        [self showBackupAlertWithTitle:@"No backup found"
                               message:@"Save a backup first, or pick an Android .json backup in the web UI."];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[YKWebSession shared] restoreBackupAtPath:latest completion:^(BOOL success, NSString *message) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf showBackupAlertWithTitle:(success ? @"Backup restored" : @"Restore failed") message:message];
            if (success) { [weakSelf.webView reload]; }
        });
    }];
}

- (void)showBackupAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

/// Mirrors flipping Settings → Performance Mode: store the same local-storage
/// flag the web UI's switch writes, reload so it re-renders with the profile,
/// and apply the native boost immediately.
- (void)setPerformanceMode:(BOOL)enabled {
    [YKPerformance setEnabled:enabled];
    NSString *js = [NSString stringWithFormat:
        @"try{localStorage.setItem('performance_mode','%@');location.reload();}catch(e){}",
        enabled ? @"true" : @"false"];
    [self.webView evaluateJavaScript:js completionHandler:nil];
}

- (void)updateAllSources {
    __weak typeof(self) weakSelf = self;
    YKRepository *repo = [YKExtensionCatalog shared].repositories.firstObject;
    [[YKExtensionCatalog shared] loadCatalogForRepository:repo
                                               completion:^(NSArray<YKExtensionEntry *> *entries, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!entries) {
                [weakSelf showBackupAlertWithTitle:@"Update failed"
                                           message:error ?: @"Could not load the repository"];
                return;
            }
            NSMutableArray<YKExtensionEntry *> *updates = [NSMutableArray array];
            for (YKExtensionEntry *entry in entries) {
                if (entry.updateAvailable && entry.hasIOSBuild) { [updates addObject:entry]; }
            }
            NSLog(@"Yakushi: update-all found %lu update(s)", (unsigned long)updates.count);
            if (!updates.count) {
                [weakSelf showBackupAlertWithTitle:@"Up to date"
                                           message:@"All installed sources are up to date."];
                return;
            }
            [[YKExtensionCatalog shared] installEntries:updates completion:^(NSUInteger installed, NSUInteger failed) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    NSString *body = failed
                        ? [NSString stringWithFormat:@"Updated %lu source(s); %lu failed.",
                           (unsigned long)installed, (unsigned long)failed]
                        : [NSString stringWithFormat:@"Updated %lu source(s). The server is reloading them.",
                           (unsigned long)installed];
                    [weakSelf showBackupAlertWithTitle:failed ? @"Update finished" : @"Updated" message:body];
                });
            }];
        });
    }];
}

/// Opens Settings → Backup and Restore and triggers its file picker.
- (void)openRestorePicker {
    self.pendingRestoreClick = YES;
    NSString *url = [[YKServerManager shared].serverURL stringByAppendingString:@"settings/backup"];
    [self.webView loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:url]
                                              cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                          timeoutInterval:30]];
}

- (void)presentSources {
    [self presentSourcesController:nil];
}

- (void)presentSourcesTab:(NSInteger)tab {
    [self presentSourcesController:nil tab:tab];
}

- (void)presentSourcesWithRepositoryInput:(NSString *)input {
    [self presentSourcesWithRepositoryInput:input tab:1];
}

- (void)presentSourcesWithRepositoryInput:(NSString *)input tab:(NSInteger)tab {
    if (!input.length) {
        [self presentSourcesTab:tab];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] addRepositoryFromInput:input completion:^(YKRepository *repository, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (repository) {
                [weakSelf presentSourcesController:repository tab:tab];
            } else {
                UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Repository"
                                                                               message:error ?: @"Could not add the repository"
                                                                        preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
                [weakSelf presentViewController:alert animated:YES completion:nil];
            }
        });
    }];
}

- (void)installSourceNamed:(NSString *)name repositoryInput:(NSString *)input {
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] installSourceNamed:name repositoryInput:input completion:^(NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *title = error ? @"Install failed" : @"Source installed";
            NSString *body = error ?: [NSString stringWithFormat:
                @"%@ was installed and the server is reloading it.", name];
            UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                           message:body
                                                                    preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
            [weakSelf presentViewController:alert animated:YES completion:nil];
        });
    }];
}

/// Installs the named Keiyoushi extension JAR (deep link / automation).
- (void)installKeiyoushiNamed:(NSString *)name {
    if (!name.length) { return; }
    YKRepository *repo = nil;
    for (YKRepository *candidate in [YKExtensionCatalog shared].repositories) {
        if (candidate.keiyoushi) { repo = candidate; break; }
    }
    if (!repo) {
        [self showBackupAlertWithTitle:@"Keiyoushi" message:@"The Keiyoushi repository is not available."];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] loadCatalogForRepository:repo completion:^(NSArray<YKExtensionEntry *> *entries, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            YKExtensionEntry *found = nil;
            for (YKExtensionEntry *entry in entries) {
                if ([entry.displayName caseInsensitiveCompare:name] == NSOrderedSame ||
                    [entry.name caseInsensitiveCompare:name] == NSOrderedSame) {
                    found = entry;
                    break;
                }
            }
            if (!found) {
                [weakSelf showBackupAlertWithTitle:@"Keiyoushi" message:[NSString stringWithFormat:@"%@ was not found in the Keiyoushi catalog.", name]];
                return;
            }
            [[YKKeiyoushiBridge shared] installJarFromURL:found.jarURL
                                               packageName:found.packageName
                                                   version:found.versionName
                                                completion:^(NSString *installError) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (installError) {
                        [weakSelf showBackupAlertWithTitle:@"Install failed" message:installError];
                    } else {
                        [weakSelf showBackupAlertWithTitle:@"Installed"
                                                   message:[NSString stringWithFormat:@"%@ was installed into the JVM.", found.displayName]];
                    }
                });
            }];
        });
    }];
}

- (void)presentSourcesController:(YKRepository *)repository {
    [self presentSourcesController:repository tab:0];
}

- (void)presentSourcesController:(YKRepository *)repository tab:(NSInteger)tab {
    YKExtensionsViewController *sources = [[YKExtensionsViewController alloc] init];
    sources.initialRepository = repository;
    sources.initialTab = tab;
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:sources];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = navigation.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 24;
    }
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)presentServerSheet {
    [self openServerSheet];
}

- (void)openServerSheet {
    YKServerViewController *controller = [[YKServerViewController alloc] init];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:controller];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = navigation.sheetPresentationController;
        sheet.detents = @[[UISheetPresentationControllerDetent mediumDetent],
                          [UISheetPresentationControllerDetent largeDetent]];
        sheet.prefersGrabberVisible = YES;
        sheet.preferredCornerRadius = 24;
    }
    [self presentViewController:navigation animated:YES completion:nil];
}

#pragma mark - WKNavigationDelegate

- (void)webView:(WKWebView *)webView didStartProvisionalNavigation:(WKNavigation *)navigation {
    self.progressView.hidden = NO;
    [self.progressView setProgress:0.1 animated:NO];
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    [self.progressView setProgress:1 animated:YES];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ self.progressView.hidden = YES; });
    [self hideOverlay];
    [self updateStatusBarStyleFromPage];
    if (self.pendingRestoreClick) {
        self.pendingRestoreClick = NO;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [self.webView evaluateJavaScript:
                @"(function(){var i=document.getElementById('backup-file-input');"
                 "if(i){i.click();return true;}return false;})()"
                   completionHandler:nil];
        });
    }
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (error.code == NSURLErrorCancelled) { return; }
    YKServerManager *manager = [YKServerManager shared];
    if (!manager.isRunning) { return; }
    [self showOverlayWithText:[NSString stringWithFormat:@"Could not reach the server.\n%@", error.localizedDescription]
                       spinner:NO];
}

- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    NSURL *url = navigationAction.request.URL;
    BOOL isLocal = [url.host isEqualToString:@"127.0.0.1"] || [url.host isEqualToString:@"localhost"];
    if (!isLocal && (navigationAction.navigationType == WKNavigationTypeLinkActivated)) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        decisionHandler(WKNavigationActionPolicyCancel);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

#pragma mark - WKUIDelegate

- (WKWebView *)webView:(WKWebView *)webView
createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
   forNavigationAction:(WKNavigationAction *)navigationAction
        windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (!navigationAction.targetFrame.isMainFrame) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

/// Synchronous bridge used by `window.TanoshiApp` (backup saving, export
/// saving, installing the sources a restored backup needs).
- (void)webView:(WKWebView *)webView
runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
     defaultText:(NSString *)defaultText
initiatedByFrame:(WKFrameInfo *)frame
completionHandler:(void (^)(NSString * _Nullable))completionHandler {
    static NSString *const prefix = @"yakushi:";
    if ([prompt hasPrefix:prefix]) {
        NSString *command = [prompt substringFromIndex:prefix.length];
        NSString *result = [self.appBridge handleCommand:command payload:defaultText];
        completionHandler(result);
        return;
    }

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:prompt
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.text = defaultText;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                              style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *action) {
        completionHandler(defaultText);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        completionHandler(alert.textFields.firstObject.text ?: defaultText);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

/// `<input type="file">` — the Restore flow reads the picked backup with a
/// FileReader, which only works when the app supplies the panel.
- (void)webView:(WKWebView *)webView
runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
initiatedByFrame:(WKFrameInfo *)frame
completionHandler:(void (^)(NSArray<NSURL *> * _Nullable))completionHandler {
    self.openPanelCompletion = completionHandler;
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initWithDocumentTypes:@[@"public.json", @"public.data"]
                                                              inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    void (^completion)(NSArray<NSURL *> *) = self.openPanelCompletion;
    self.openPanelCompletion = nil;
    if (completion) { completion(urls); }
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    void (^completion)(NSArray<NSURL *> *) = self.openPanelCompletion;
    self.openPanelCompletion = nil;
    if (completion) { completion(nil); }
}

- (void)webView:(WKWebView *)webView
runJavaScriptAlertPanelWithMessage:(NSString *)message
initiatedByFrame:(WKFrameInfo *)frame
completionHandler:(void (^)(void))completionHandler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    completionHandler();
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    if (!self.pageIsLight) { return UIStatusBarStyleLightContent; }
    if (@available(iOS 13.0, *)) { return UIStatusBarStyleDarkContent; }
    return UIStatusBarStyleDefault;
}

/// The web UI ships with light and dark themes; keep the clock/battery legible.
- (void)updateStatusBarStyleFromPage {
    __weak typeof(self) weakSelf = self;
    [self.webView evaluateJavaScript:
        @"(function(){var c=getComputedStyle(document.body).backgroundColor;"
         "var m=c.match(/rgba?\\((\\d+),\\s*(\\d+),\\s*(\\d+)/);"
         "if(!m){return true;}var l=(0.2126*+m[1]+0.7152*+m[2]+0.0722*+m[3])/255;return l>0.5;})()"
        completionHandler:^(id result, NSError *error) {
        if (error || ![result isKindOfClass:[NSNumber class]]) { return; }
        BOOL light = [(NSNumber *)result boolValue];
        if (light == self.pageIsLight) { return; }
        weakSelf.pageIsLight = light;
        [weakSelf setNeedsStatusBarAppearanceUpdate];
    }];
}

@end
