#import "YKSettingsViewController.h"
#import "YKServerManager.h"
#import "YKTheme.h"
#import "YKWebSession.h"

@interface YKSettingsViewController () <UITextFieldDelegate>
@property (nonatomic, strong) UITextField *portField;
@property (nonatomic, strong) UISwitch *keepAliveSwitch;
@property (nonatomic, strong) UILabel *usageLabel;
@end

@implementation YKSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Settings";
    self.view.backgroundColor = YKColorBackground();
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: YKColorPrimaryText()};

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:20],
        [stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24],
    ]];

    [stack addArrangedSubview:[self sectionTitle:@"SERVER"]];

    YKCardView *serverCard = [YKCardView new];
    UIStackView *serverStack = [[UIStackView alloc] init];
    serverStack.axis = UILayoutConstraintAxisVertical;
    serverStack.spacing = 12;
    serverStack.translatesAutoresizingMaskIntoConstraints = NO;
    [serverCard addSubview:serverStack];
    [NSLayoutConstraint activateConstraints:@[
        [serverStack.topAnchor constraintEqualToAnchor:serverCard.topAnchor constant:16],
        [serverStack.leadingAnchor constraintEqualToAnchor:serverCard.leadingAnchor constant:16],
        [serverStack.trailingAnchor constraintEqualToAnchor:serverCard.trailingAnchor constant:-16],
        [serverStack.bottomAnchor constraintEqualToAnchor:serverCard.bottomAnchor constant:-16],
    ]];

    UILabel *portLabel = [[UILabel alloc] init];
    portLabel.text = @"Port";
    portLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    portLabel.textColor = YKColorPrimaryText();

    self.portField = [[UITextField alloc] init];
    self.portField.text = [NSString stringWithFormat:@"%ld", (long)[YKServerManager shared].port];
    self.portField.keyboardType = UIKeyboardTypeNumberPad;
    self.portField.textAlignment = NSTextAlignmentRight;
    self.portField.textColor = YKColorAccent();
    self.portField.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightMedium];
    self.portField.delegate = self;
    [self.portField.widthAnchor constraintEqualToConstant:100].active = YES;

    UIStackView *portRow = [[UIStackView alloc] initWithArrangedSubviews:@[portLabel, self.portField]];
    portRow.axis = UILayoutConstraintAxisHorizontal;
    portRow.alignment = UIStackViewAlignmentCenter;

    UILabel *portHint = [[UILabel alloc] init];
    portHint.text = @"The server listens on this port on all network interfaces. Changing it restarts the server.";
    portHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    portHint.textColor = YKColorSecondaryText();
    portHint.numberOfLines = 0;

    UILabel *keepAliveLabel = [[UILabel alloc] init];
    keepAliveLabel.text = @"Keep running in background";
    keepAliveLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    keepAliveLabel.textColor = YKColorPrimaryText();

    self.keepAliveSwitch = [[UISwitch alloc] init];
    self.keepAliveSwitch.onTintColor = YKColorAccent();
    self.keepAliveSwitch.on = [YKServerManager shared].keepAliveInBackground;
    [self.keepAliveSwitch addTarget:self action:@selector(keepAliveChanged) forControlEvents:UIControlEventValueChanged];

    UIStackView *keepAliveRow = [[UIStackView alloc] initWithArrangedSubviews:@[keepAliveLabel, self.keepAliveSwitch]];
    keepAliveRow.axis = UILayoutConstraintAxisHorizontal;
    keepAliveRow.alignment = UIStackViewAlignmentCenter;
    keepAliveRow.distribution = UIStackViewDistributionFill;
    [keepAliveLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *keepAliveHint = [[UILabel alloc] init];
    keepAliveHint.text = @"Plays a silent audio stream while the app is in the background so iOS keeps the manga server and its extension workers alive.";
    keepAliveHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    keepAliveHint.textColor = YKColorSecondaryText();
    keepAliveHint.numberOfLines = 0;

    UIButton *apply = [UIButton buttonWithType:UIButtonTypeSystem];
    [apply setTitle:@"Apply and restart server" forState:UIControlStateNormal];
    apply.backgroundColor = YKColorAccent();
    [apply setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    apply.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    apply.layer.cornerRadius = 12;
    apply.layer.cornerCurve = kCACornerCurveContinuous;
    [apply.heightAnchor constraintEqualToConstant:44].active = YES;
    [apply addTarget:self action:@selector(applyPort) forControlEvents:UIControlEventTouchUpInside];

    [serverStack addArrangedSubview:portRow];
    [serverStack addArrangedSubview:portHint];
    [serverStack addArrangedSubview:keepAliveRow];
    [serverStack addArrangedSubview:keepAliveHint];
    [serverStack addArrangedSubview:apply];
    [stack addArrangedSubview:serverCard];

    [stack addArrangedSubview:[self sectionTitle:@"STORAGE"]];
    YKCardView *storageCard = [YKCardView new];
    UIStackView *storageStack = [[UIStackView alloc] init];
    storageStack.axis = UILayoutConstraintAxisVertical;
    storageStack.spacing = 10;
    storageStack.translatesAutoresizingMaskIntoConstraints = NO;
    [storageCard addSubview:storageStack];
    [NSLayoutConstraint activateConstraints:@[
        [storageStack.topAnchor constraintEqualToAnchor:storageCard.topAnchor constant:16],
        [storageStack.leadingAnchor constraintEqualToAnchor:storageCard.leadingAnchor constant:16],
        [storageStack.trailingAnchor constraintEqualToAnchor:storageCard.trailingAnchor constant:-16],
        [storageStack.bottomAnchor constraintEqualToAnchor:storageCard.bottomAnchor constant:-16],
    ]];

    UILabel *path = [[UILabel alloc] init];
    path.text = [YKServerManager shared].dataDirectory;
    path.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    path.textColor = YKColorSecondaryText();
    path.numberOfLines = 0;

    self.usageLabel = [[UILabel alloc] init];
    self.usageLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    self.usageLabel.textColor = YKColorSecondaryText();

    UIButton *reset = [UIButton buttonWithType:UIButtonTypeSystem];
    [reset setTitle:@"Erase library and server data" forState:UIControlStateNormal];
    [reset setTitleColor:YKColorDanger() forState:UIControlStateNormal];
    reset.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    reset.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [reset addTarget:self action:@selector(confirmReset) forControlEvents:UIControlEventTouchUpInside];

    [storageStack addArrangedSubview:path];
    [storageStack addArrangedSubview:self.usageLabel];
    [storageStack addArrangedSubview:reset];
    [stack addArrangedSubview:storageCard];

    [stack addArrangedSubview:[self sectionTitle:@"BACKUP"]];

    YKCardView *backupCard = [YKCardView new];
    UIStackView *backupStack = [[UIStackView alloc] init];
    backupStack.axis = UILayoutConstraintAxisVertical;
    backupStack.spacing = 10;
    backupStack.translatesAutoresizingMaskIntoConstraints = NO;
    [backupCard addSubview:backupStack];
    [NSLayoutConstraint activateConstraints:@[
        [backupStack.topAnchor constraintEqualToAnchor:backupCard.topAnchor constant:16],
        [backupStack.leadingAnchor constraintEqualToAnchor:backupCard.leadingAnchor constant:16],
        [backupStack.trailingAnchor constraintEqualToAnchor:backupCard.trailingAnchor constant:-16],
        [backupStack.bottomAnchor constraintEqualToAnchor:backupCard.bottomAnchor constant:-16],
    ]];

    UILabel *backupHint = [[UILabel alloc] init];
    backupHint.text = @"Backups are the same .json format the Android server uses, so files move freely between both apps. Android backups can be restored from the web UI with “Choose Backup File”.";
    backupHint.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    backupHint.textColor = YKColorSecondaryText();
    backupHint.numberOfLines = 0;

    UIButton *saveBackup = [UIButton buttonWithType:UIButtonTypeSystem];
    [saveBackup setTitle:@"Save backup now" forState:UIControlStateNormal];
    [saveBackup setTitleColor:YKColorAccent() forState:UIControlStateNormal];
    saveBackup.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    saveBackup.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [saveBackup addTarget:self action:@selector(saveBackupNow) forControlEvents:UIControlEventTouchUpInside];

    UIButton *restoreBackup = [UIButton buttonWithType:UIButtonTypeSystem];
    [restoreBackup setTitle:@"Restore latest backup" forState:UIControlStateNormal];
    [restoreBackup setTitleColor:YKColorAccent() forState:UIControlStateNormal];
    restoreBackup.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    restoreBackup.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    [restoreBackup addTarget:self action:@selector(restoreLatestBackup) forControlEvents:UIControlEventTouchUpInside];

    [backupStack addArrangedSubview:saveBackup];
    [backupStack addArrangedSubview:restoreBackup];
    [backupStack addArrangedSubview:backupHint];
    [stack addArrangedSubview:backupCard];

    [stack addArrangedSubview:[self sectionTitle:@"ABOUT"]];
    YKCardView *aboutCard = [YKCardView new];
    UIStackView *aboutStack = [[UIStackView alloc] init];
    aboutStack.axis = UILayoutConstraintAxisVertical;
    aboutStack.spacing = 6;
    aboutStack.translatesAutoresizingMaskIntoConstraints = NO;
    [aboutCard addSubview:aboutStack];
    [NSLayoutConstraint activateConstraints:@[
        [aboutStack.topAnchor constraintEqualToAnchor:aboutCard.topAnchor constant:16],
        [aboutStack.leadingAnchor constraintEqualToAnchor:aboutCard.leadingAnchor constant:16],
        [aboutStack.trailingAnchor constraintEqualToAnchor:aboutCard.trailingAnchor constant:-16],
        [aboutStack.bottomAnchor constraintEqualToAnchor:aboutCard.bottomAnchor constant:-16],
    ]];

    UILabel *version = [[UILabel alloc] init];
    version.text = @"Yakushi Server for iOS 1.0.1";
    version.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    version.textColor = YKColorPrimaryText();

    UILabel *engine = [[UILabel alloc] init];
    engine.text = @"Tanoshi engine 0.40.0 · plugins 0.38.0";
    engine.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    engine.textColor = YKColorSecondaryText();

    [aboutStack addArrangedSubview:version];
    [aboutStack addArrangedSubview:engine];
    [stack addArrangedSubview:aboutCard];

    [self refreshUsage];
}

- (UILabel *)sectionTitle:(NSString *)text {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    label.textColor = YKColorSecondaryText();
    label.translatesAutoresizingMaskIntoConstraints = NO;
    [label.heightAnchor constraintGreaterThanOrEqualToConstant:16].active = YES;
    return label;
}

- (void)refreshUsage {
    NSString *path = [YKServerManager shared].dataDirectory;
    unsigned long long size = 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:path];
    for (NSString *file in enumerator) {
        NSDictionary *attributes = [fm attributesOfItemAtPath:[path stringByAppendingPathComponent:file] error:nil];
        size += attributes.fileSize;
    }
    self.usageLabel.text = [NSString stringWithFormat:@"Using %@", [NSByteCountFormatter stringFromByteCount:(long long)size
                                                                                                countStyle:NSByteCountFormatterCountStyleFile]];
}

- (void)keepAliveChanged {
    [YKServerManager shared].keepAliveInBackground = self.keepAliveSwitch.isOn;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"YKKeepAliveSettingChanged" object:nil];
}

- (void)applyPort {
    NSInteger port = self.portField.text.integerValue;
    if (port < 1024 || port > 65535) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Invalid port"
                                                                       message:@"Choose a port between 1024 and 65535."
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    YKServerManager *manager = [YKServerManager shared];
    if (port != manager.port) {
        [manager stop];
        [[NSUserDefaults standardUserDefaults] setInteger:port forKey:@"YakushiServerPort"];
        [[NSFileManager defaultManager] removeItemAtPath:manager.configPath error:nil];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [manager start]; });
    } else {
        [manager restart];
    }
    [self toast:@"Restarting server…"];
}

- (void)confirmReset {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Erase server data?"
                                                                   message:@"This deletes the Tanoshi database, downloaded chapters and installed plugins. It cannot be undone."
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [alert addAction:[UIAlertAction actionWithTitle:@"Erase everything" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[YKServerManager shared] resetServerData];
        [self refreshUsage];
        [self toast:@"Server data erased"];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    alert.popoverPresentationController.sourceView = self.view;
    alert.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)toast:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:message preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:alert animated:YES completion:nil];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ [alert dismissViewControllerAnimated:YES completion:nil]; });
}

@end
