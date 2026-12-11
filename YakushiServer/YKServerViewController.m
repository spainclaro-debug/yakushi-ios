#import "YKServerViewController.h"
#import "YKServerManager.h"
#import "YKTheme.h"
#import "YKSettingsViewController.h"
#import "YKLogViewController.h"
#import "YKExtensionsViewController.h"
#import "YKQRCode.h"

@interface YKServerViewController ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *stack;
@property (nonatomic, strong) YKStatusDotView *dot;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *urlLabel;
@property (nonatomic, strong) UILabel *lanLabel;
@property (nonatomic, strong) UIImageView *qrView;
@property (nonatomic, strong) UILabel *qrHint;
@property (nonatomic, strong) UIButton *primaryButton;
@property (nonatomic, strong) UILabel *storageLabel;
@end

@implementation YKServerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Yakushi Server";
    self.view.backgroundColor = YKColorBackground();

    UIBarButtonItem *close = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"xmark"]
                                                             style:UIBarButtonItemStylePlain
                                                            target:self
                                                            action:@selector(close)];
    close.tintColor = YKColorSecondaryText();
    self.navigationItem.rightBarButtonItem = close;
    self.navigationController.navigationBar.tintColor = YKColorAccent();
    self.navigationController.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: YKColorPrimaryText()};
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.translucent = YES;

    self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    self.stack = [[UIStackView alloc] init];
    self.stack.axis = UILayoutConstraintAxisVertical;
    self.stack.spacing = 16;
    self.stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.stack.topAnchor constraintEqualToAnchor:self.scrollView.topAnchor constant:20],
        [self.stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [self.stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [self.stack.bottomAnchor constraintEqualToAnchor:self.scrollView.bottomAnchor constant:-24],
    ]];

    [self buildStatusCard];
    [self buildLanCard];
    [self buildActionsCard];
    [self buildStorageLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(refresh)
                                                 name:YKServerStateDidChangeNotification
                                               object:nil];
    [self refresh];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Cards

- (void)buildStatusCard {
    YKCardView *card = [YKCardView new];
    UIStackView *inner = [[UIStackView alloc] init];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 10;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18],
    ]];

    UIView *titleRow = [[UIView alloc] init];
    self.dot = [YKStatusDotView new];
    [titleRow addSubview:self.dot];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Local server";
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    title.textColor = YKColorPrimaryText();
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [titleRow addSubview:title];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightRegular];
    self.statusLabel.textColor = YKColorSecondaryText();
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.textAlignment = NSTextAlignmentRight;
    [titleRow addSubview:self.statusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.dot.centerYAnchor constraintEqualToAnchor:titleRow.centerYAnchor],
        [self.dot.leadingAnchor constraintEqualToAnchor:titleRow.leadingAnchor],
        [title.leadingAnchor constraintEqualToAnchor:self.dot.trailingAnchor constant:10],
        [title.centerYAnchor constraintEqualToAnchor:titleRow.centerYAnchor],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:titleRow.trailingAnchor],
        [self.statusLabel.centerYAnchor constraintEqualToAnchor:titleRow.centerYAnchor],
        [self.statusLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8],
        [titleRow.heightAnchor constraintGreaterThanOrEqualToConstant:24],
    ]];

    self.urlLabel = [[UILabel alloc] init];
    self.urlLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    self.urlLabel.textColor = YKColorAccent();
    self.urlLabel.numberOfLines = 1;
    self.urlLabel.adjustsFontSizeToFitWidth = YES;
    self.urlLabel.minimumScaleFactor = 0.7;

    UIButton *copy = [UIButton buttonWithType:UIButtonTypeSystem];
    [copy setImage:[UIImage systemImageNamed:@"doc.on.doc"] forState:UIControlStateNormal];
    copy.tintColor = YKColorSecondaryText();
    [copy addTarget:self action:@selector(copyURL) forControlEvents:UIControlEventTouchUpInside];
    [copy.widthAnchor constraintEqualToConstant:36].active = YES;
    [copy.heightAnchor constraintEqualToConstant:36].active = YES;

    UIStackView *urlRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.urlLabel, copy]];
    urlRow.axis = UILayoutConstraintAxisHorizontal;
    urlRow.alignment = UIStackViewAlignmentCenter;
    urlRow.spacing = 8;

    [inner addArrangedSubview:titleRow];
    [inner addArrangedSubview:urlRow];
    [self.stack addArrangedSubview:card];
}

- (void)buildLanCard {
    YKCardView *card = [YKCardView new];
    UIStackView *inner = [[UIStackView alloc] init];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 12;
    inner.alignment = UIStackViewAlignmentCenter;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18],
    ]];

    UILabel *title = [[UILabel alloc] init];
    title.text = @"Open from another device";
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    title.textColor = YKColorPrimaryText();
    title.textAlignment = NSTextAlignmentCenter;

    self.lanLabel = [[UILabel alloc] init];
    self.lanLabel.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightMedium];
    self.lanLabel.textColor = YKColorAccent();
    self.lanLabel.textAlignment = NSTextAlignmentCenter;
    self.lanLabel.numberOfLines = 1;
    self.lanLabel.adjustsFontSizeToFitWidth = YES;
    self.lanLabel.minimumScaleFactor = 0.7;

    self.qrView = [[UIImageView alloc] init];
    self.qrView.contentMode = UIViewContentModeScaleAspectFit;
    self.qrView.backgroundColor = UIColor.whiteColor;
    self.qrView.layer.cornerRadius = 12;
    self.qrView.layer.cornerCurve = kCACornerCurveContinuous;
    self.qrView.clipsToBounds = YES;
    [self.qrView.widthAnchor constraintEqualToConstant:190].active = YES;
    [self.qrView.heightAnchor constraintEqualToConstant:190].active = YES;

    self.qrHint = [[UILabel alloc] init];
    self.qrHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.qrHint.textColor = YKColorSecondaryText();
    self.qrHint.textAlignment = NSTextAlignmentCenter;
    self.qrHint.numberOfLines = 0;

    UIButton *copyLan = [UIButton buttonWithType:UIButtonTypeSystem];
    [copyLan setTitle:@"Copy address" forState:UIControlStateNormal];
    copyLan.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [copyLan addTarget:self action:@selector(copyLanURL) forControlEvents:UIControlEventTouchUpInside];

    [inner addArrangedSubview:title];
    [inner addArrangedSubview:self.lanLabel];
    [inner addArrangedSubview:self.qrView];
    [inner addArrangedSubview:self.qrHint];
    [inner addArrangedSubview:copyLan];
    [self.stack addArrangedSubview:card];
}

- (void)buildActionsCard {
    YKCardView *card = [YKCardView new];
    UIStackView *inner = [[UIStackView alloc] init];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 10;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:16],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16],
    ]];

    self.primaryButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.primaryButton.backgroundColor = YKColorAccent();
    [self.primaryButton setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    self.primaryButton.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    self.primaryButton.layer.cornerRadius = 12;
    self.primaryButton.layer.cornerCurve = kCACornerCurveContinuous;
    [self.primaryButton.heightAnchor constraintEqualToConstant:44].active = YES;
    [self.primaryButton addTarget:self action:@selector(primaryAction) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self actionButtonWithTitle:@"Sources" symbol:@"puzzlepiece.extension" action:@selector(openSources)],
        [self actionButtonWithTitle:@"Safari" symbol:@"safari" action:@selector(openInSafari)],
    ]];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.distribution = UIStackViewDistributionFillEqually;
    row.spacing = 10;

    UIStackView *row2 = [[UIStackView alloc] initWithArrangedSubviews:@[
        [self actionButtonWithTitle:@"Logs" symbol:@"text.alignleft" action:@selector(openLogs)],
        [self actionButtonWithTitle:@"Settings" symbol:@"gearshape" action:@selector(openSettings)],
    ]];
    row2.axis = UILayoutConstraintAxisHorizontal;
    row2.distribution = UIStackViewDistributionFillEqually;
    row2.spacing = 10;

    [inner addArrangedSubview:self.primaryButton];
    [inner addArrangedSubview:row];
    [inner addArrangedSubview:row2];
    [self.stack addArrangedSubview:card];
}

- (UIButton *)actionButtonWithTitle:(NSString *)title symbol:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.backgroundColor = [YKColorPrimaryText() colorWithAlphaComponent:0.07];
    button.tintColor = YKColorPrimaryText();
    button.layer.cornerRadius = 12;
    button.layer.cornerCurve = kCACornerCurveContinuous;
    [button.heightAnchor constraintEqualToConstant:64].active = YES;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];

    UIStackView *content = [[UIStackView alloc] init];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 4;
    content.alignment = UIStackViewAlignmentCenter;
    content.userInteractionEnabled = NO;
    content.translatesAutoresizingMaskIntoConstraints = NO;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol]];
    icon.tintColor = YKColorAccent();
    icon.contentMode = UIViewContentModeScaleAspectFit;

    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    label.textColor = YKColorPrimaryText();
    label.textAlignment = NSTextAlignmentCenter;

    [content addArrangedSubview:icon];
    [content addArrangedSubview:label];
    [button addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.centerXAnchor constraintEqualToAnchor:button.centerXAnchor],
        [content.centerYAnchor constraintEqualToAnchor:button.centerYAnchor],
    ]];
    return button;
}

- (void)buildStorageLabel {
    self.storageLabel = [[UILabel alloc] init];
    self.storageLabel.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    self.storageLabel.textColor = YKColorSecondaryText();
    self.storageLabel.numberOfLines = 0;
    self.storageLabel.textAlignment = NSTextAlignmentCenter;
    [self.stack addArrangedSubview:self.storageLabel];
}

#pragma mark - State

- (void)refresh {
    YKServerManager *manager = [YKServerManager shared];
    self.urlLabel.text = manager.serverURL;

    NSString *lan = manager.lanURL;
    self.lanLabel.text = lan ?: @"No Wi-Fi network";
    self.qrView.hidden = (lan == nil);
    self.qrHint.text = lan ? @"Scan to open Yakushi on a phone or tablet\non the same Wi-Fi."
                           : @"Connect this iPhone to Wi-Fi to share the server.";
    self.qrView.image = lan ? [self qrImageForString:lan] : nil;

    switch (manager.state) {
        case YKServerStateRunning:
            self.dot.dotColor = YKColorSuccess();
            self.statusLabel.text = @"Running";
            [self.primaryButton setTitle:@"Restart server" forState:UIControlStateNormal];
            break;
        case YKServerStateStarting:
            self.dot.dotColor = YKColorWarning();
            self.statusLabel.text = @"Starting…";
            [self.primaryButton setTitle:@"Starting…" forState:UIControlStateNormal];
            break;
        case YKServerStateFailed:
            self.dot.dotColor = YKColorDanger();
            self.statusLabel.text = @"Crashed";
            [self.primaryButton setTitle:@"Start server" forState:UIControlStateNormal];
            break;
        case YKServerStateStopped:
            self.dot.dotColor = YKColorSecondaryText();
            self.statusLabel.text = @"Stopped";
            [self.primaryButton setTitle:@"Start server" forState:UIControlStateNormal];
            break;
    }

    self.storageLabel.text = [NSString stringWithFormat:@"Data: %@", manager.dataDirectory];
}

#pragma mark - QR

- (UIImage *)qrImageForString:(NSString *)string {
    return YKQRCodeImage(string, 600);
}

#pragma mark - Actions

- (void)primaryAction {
    YKServerManager *manager = [YKServerManager shared];
    switch (manager.state) {
        case YKServerStateRunning:
            [manager restart];
            break;
        case YKServerStateStarting:
            [manager stop];
            break;
        default:
            [manager start];
            break;
    }
    [self refresh];
}

- (void)copyURL {
    UIPasteboard.generalPasteboard.string = [YKServerManager shared].serverURL;
    [self toast:@"Address copied"];
}

- (void)copyLanURL {
    NSString *lan = [[YKServerManager shared] lanURL];
    if (!lan) { return; }
    UIPasteboard.generalPasteboard.string = lan;
    [self toast:@"LAN address copied"];
}

- (void)toast:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:alert animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [alert dismissViewControllerAnimated:YES completion:nil]; });
}

- (void)openInSafari {
    NSURL *url = [NSURL URLWithString:[YKServerManager shared].serverURL];
    if (url) { [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil]; }
}

- (void)openSources {
    YKExtensionsViewController *sources = [[YKExtensionsViewController alloc] init];
    [self.navigationController pushViewController:sources animated:YES];
}

- (void)openLogs {
    YKLogViewController *logs = [[YKLogViewController alloc] init];
    [self.navigationController pushViewController:logs animated:YES];
}

- (void)openSettings {
    YKSettingsViewController *settings = [[YKSettingsViewController alloc] init];
    [self.navigationController pushViewController:settings animated:YES];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
