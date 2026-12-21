#import "YKExtensionsViewController.h"
#import "YKExtensionCatalog.h"
#import "YKServerManager.h"
#import "YKTheme.h"
#import "YKKeiyoushiBridge.h"

#pragma mark - Tag picker

/// Multi-select language-tag dialog used by "Install all from Tanoshi" and
/// "Uninstall all from Tanoshi" (mirrors the Android tag pickers).
@interface YKTagPickerViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, copy) NSString *dialogTitle;
@property (nonatomic, copy) NSString *dialogBody;
@property (nonatomic, copy) NSArray<NSString *> *tags;
@property (nonatomic, strong) NSMutableSet<NSString *> *selected;
@property (nonatomic, copy) void (^onConfirm)(NSSet<NSString *> *selected);
@property (nonatomic, assign) BOOL requiresSelection;
@property (nonatomic, strong) UIBarButtonItem *confirmItem;
@end

@implementation YKTagPickerViewController

- (instancetype)initWithTitle:(NSString *)title
                         body:(NSString *)body
                         tags:(NSArray<NSString *> *)tags
                     selected:(NSSet<NSString *> *)selected
            requiresSelection:(BOOL)requiresSelection
                    onConfirm:(void (^)(NSSet<NSString *> *))onConfirm {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _dialogTitle = [title copy];
        _dialogBody = [body copy];
        _tags = [tags copy];
        _selected = [NSMutableSet setWithSet:selected ?: [NSSet set]];
        _requiresSelection = requiresSelection;
        _onConfirm = [onConfirm copy];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.dialogTitle;
    self.view.backgroundColor = YKColorBackground();
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"All tags"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(selectAll)];
    self.navigationItem.leftBarButtonItem.tintColor = YKColorAccent();
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Clear tags"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(clearAll)];
    self.navigationItem.rightBarButtonItem.tintColor = YKColorAccent();

    UILabel *body = [[UILabel alloc] init];
    body.text = self.dialogBody;
    body.numberOfLines = 0;
    body.font = [UIFont systemFontOfSize:13];
    body.textColor = YKColorSecondaryText();
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:body];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = YKColorBackground();
    self.tableView.separatorColor = YKColorCardBorder();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 44;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.tableView];

    UIBarButtonItem *confirm = [[UIBarButtonItem alloc] initWithTitle:@"Confirm"
                                                                style:UIBarButtonItemStyleDone
                                                               target:self
                                                               action:@selector(confirm)];
    confirm.tintColor = YKColorAccent();
    confirm.enabled = [self canConfirm];
    self.confirmItem = confirm;
    self.navigationItem.rightBarButtonItems = @[confirm, self.navigationItem.rightBarButtonItem];

    [NSLayoutConstraint activateConstraints:@[
        [body.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:12],
        [body.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:20],
        [body.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [self.tableView.topAnchor constraintEqualToAnchor:body.bottomAnchor constant:10],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (BOOL)canConfirm {
    return !self.requiresSelection || self.selected.count > 0;
}

- (void)refreshConfirm {
    self.confirmItem.enabled = [self canConfirm];
    [self.tableView reloadData];
}

- (void)selectAll {
    [self.selected addObjectsFromArray:self.tags];
    [self refreshConfirm];
}

- (void)clearAll {
    [self.selected removeAllObjects];
    [self refreshConfirm];
}

- (void)confirm {
    if (![self canConfirm]) { return; }
    NSSet<NSString *> *chosen = [self.selected copy];
    void (^callback)(NSSet<NSString *> *) = self.onConfirm;
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        if (callback) { callback(chosen); }
        (void)weakSelf;
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.tags.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"tag";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.backgroundColor = YKColorBackground();
        cell.textLabel.textColor = YKColorPrimaryText();
    }
    NSString *tag = self.tags[indexPath.row];
    cell.textLabel.text = [tag isEqualToString:[YKExtensionCatalog untaggedTag]] ? @"(notags)" : [NSString stringWithFormat:@"(%@)", tag];
    cell.accessoryType = [self.selected containsObject:tag] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.tintColor = YKColorAccent();
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *tag = self.tags[indexPath.row];
    if ([self.selected containsObject:tag]) { [self.selected removeObject:tag]; }
    else { [self.selected addObject:tag]; }
    [self refreshConfirm];
}

@end

#pragma mark - Sources view controller

@interface YKExtensionsViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISegmentedControl *tabControl;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIProgressView *bulkProgressView;
@property (nonatomic, strong) UILabel *bulkLabel;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) NSArray<YKRepository *> *repositories;
@property (nonatomic, strong) YKRepository *selectedRepository;
@property (nonatomic, strong) NSArray<YKExtensionEntry *> *entries;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL showTanoshi;
@property (nonatomic, assign) NSInteger tab;
@property (nonatomic, copy) NSString *busyExtensionName;
@property (nonatomic, assign) BOOL bulkBusy;
@property (nonatomic, strong) UIBarButtonItem *updateAllItem;
@property (nonatomic, strong) NSLayoutConstraint *searchBarHeight;
@property (nonatomic, strong) NSLayoutConstraint *bulkProgressHeight;
@property (nonatomic, strong) NSLayoutConstraint *bulkLabelHeight;
@end

@implementation YKExtensionsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Sources";
    self.view.backgroundColor = YKColorBackground();
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: YKColorPrimaryText()};

    UIBarButtonItem *reloadItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                     style:UIBarButtonItemStylePlain
                                                                    target:self
                                                                    action:@selector(reload)];
    reloadItem.tintColor = YKColorAccent();
    self.updateAllItem = [[UIBarButtonItem alloc] initWithTitle:@"Update all"
                                                          style:UIBarButtonItemStylePlain
                                                         target:self
                                                         action:@selector(updateAll)];
    self.updateAllItem.tintColor = YKColorAccent();
    self.updateAllItem.enabled = NO;
    self.navigationItem.rightBarButtonItems = @[reloadItem, self.updateAllItem];

    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"Installed", @"Add Source"]];
    self.tabControl.selectedSegmentIndex = 0;
    self.tabControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.tabControl addTarget:self action:@selector(tabChanged) forControlEvents:UIControlEventValueChanged];
    if (@available(iOS 13.0, *)) {
        self.tabControl.selectedSegmentTintColor = YKColorCard();
        self.tabControl.backgroundColor = YKColorBackground();
        [self.tabControl setTitleTextAttributes:@{NSForegroundColorAttributeName: YKColorPrimaryText()} forState:UIControlStateNormal];
    }

    self.searchBar = [[UISearchBar alloc] init];
    self.searchBar.placeholder = @"Filter sources";
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.backgroundColor = YKColorBackground();
    self.searchBar.tintColor = YKColorAccent();
    self.searchBar.hidden = YES;
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;

    self.bulkProgressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.bulkProgressView.progressTintColor = YKColorAccent();
    self.bulkProgressView.trackTintColor = YKColorCard();
    self.bulkProgressView.hidden = YES;
    self.bulkProgressView.translatesAutoresizingMaskIntoConstraints = NO;

    self.bulkLabel = [[UILabel alloc] init];
    self.bulkLabel.font = [UIFont systemFontOfSize:12];
    self.bulkLabel.textColor = YKColorSecondaryText();
    self.bulkLabel.hidden = YES;
    self.bulkLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.tableView.backgroundColor = YKColorBackground();
    self.tableView.separatorColor = YKColorCardBorder();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 64;
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;

    self.emptyLabel = [[UILabel alloc] init];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.emptyLabel.textColor = YKColorSecondaryText();
    self.emptyLabel.hidden = YES;
    self.emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color = YKColorAccent();
    self.spinner.hidesWhenStopped = YES;
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;

    for (UIView *child in @[self.tabControl, self.bulkProgressView, self.bulkLabel,
                            self.searchBar, self.tableView, self.emptyLabel, self.spinner]) {
        [self.view addSubview:child];
    }

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.tabControl.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [self.tabControl.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.tabControl.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        [self.tabControl.heightAnchor constraintEqualToConstant:38],
        [self.bulkProgressView.topAnchor constraintEqualToAnchor:self.tabControl.bottomAnchor constant:8],
        [self.bulkProgressView.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.bulkProgressView.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        (self.bulkProgressHeight = [self.bulkProgressView.heightAnchor constraintEqualToConstant:0]),
        [self.bulkLabel.topAnchor constraintEqualToAnchor:self.bulkProgressView.bottomAnchor constant:4],
        (self.bulkLabelHeight = [self.bulkLabel.heightAnchor constraintEqualToConstant:0]),
        [self.bulkLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],
        [self.bulkLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],
        (self.searchBarHeight = [self.searchBar.heightAnchor constraintEqualToConstant:0]),
        [self.searchBar.topAnchor constraintEqualToAnchor:self.bulkLabel.bottomAnchor constant:4],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:8],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-8],
        [self.tableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor constant:2],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
        [self.spinner.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
    ]];

    self.repositories = [YKExtensionCatalog shared].repositories;
    self.selectedRepository = self.initialRepository ?: self.repositories.firstObject;
    self.showTanoshi = YES;
    self.tab = self.initialTab;
    self.tabControl.selectedSegmentIndex = self.tab;

    [self refreshCollapsedHeights];
    [self reload];
}

/// Hidden search/progress views collapse to zero height instead of leaving a
/// gap at the top of the list.
- (void)refreshCollapsedHeights {
    self.searchBarHeight.constant = (self.tab == 1) ? 44 : 0;
    self.bulkProgressHeight.constant = self.bulkBusy ? 4 : 0;
    self.bulkLabelHeight.constant = self.bulkBusy ? 18 : 0;
    self.searchBar.hidden = (self.tab != 1);
    self.bulkProgressView.hidden = !self.bulkBusy;
    self.bulkLabel.hidden = !self.bulkBusy;
}

#pragma mark - Data helpers

- (void)tabChanged {
    self.tab = self.tabControl.selectedSegmentIndex;
    self.tableView.hidden = NO;
    [self refreshCollapsedHeights];
    [self refreshEmptyState];
    [self refreshUpdateAllState];
    [self.tableView reloadData];
}

/// Origin of the currently loaded repository: "keiyoushi" when it lists
/// Keiyoushi/Tachiyomi APK extensions, otherwise "tanoshi".
- (NSString *)currentOrigin {
    if (self.selectedRepository.keiyoushi) { return @"keiyoushi"; }
    for (YKExtensionEntry *entry in self.entries) {
        if ([entry.sourceKind isEqualToString:@"keiyoushi"]) { return @"keiyoushi"; }
    }
    return @"tanoshi";
}

- (BOOL)isKeiyoushiRepository {
    return [[self currentOrigin] isEqualToString:@"keiyoushi"];
}

- (BOOL)isKeiyoushiEntry:(YKExtensionEntry *)entry {
    return [entry.sourceKind isEqualToString:@"keiyoushi"];
}

- (BOOL)keiyoushiEntryInstalled:(YKExtensionEntry *)entry {
    if (![self isKeiyoushiEntry:entry] || !entry.packageName.length) { return NO; }
    return [[YKKeiyoushiBridge shared] jarPathForPackage:entry.packageName] != nil;
}

- (BOOL)keiyoushiEntryUpdateAvailable:(YKExtensionEntry *)entry {
    if (![self keiyoushiEntryInstalled:entry] || !entry.versionName.length) { return NO; }
    NSString *recorded = [YKKeiyoushiBridge shared].installedVersions[entry.packageName];
    return recorded.length && ![recorded isEqualToString:entry.versionName];
}

/// Update state for either kind of extension (Tanoshi dylib or Keiyoushi JAR).
- (BOOL)entryHasUpdate:(YKExtensionEntry *)entry {
    if ([self isKeiyoushiEntry:entry]) { return [self keiyoushiEntryUpdateAvailable:entry]; }
    return entry.updateAvailable && entry.hasIOSBuild;
}

/// Status shown on the right of a source cell.
- (NSString *)statusTextForEntry:(YKExtensionEntry *)entry {
    if ([self isKeiyoushiEntry:entry]) {
        if (![self keiyoushiEntryInstalled:entry]) { return @"Not installed"; }
        return [self keiyoushiEntryUpdateAvailable:entry]
            ? @"Installed · Update available" : @"Installed · Latest";
    }
    return entry.statusText;
}

- (NSArray<YKExtensionEntry *> *)installedEntries {
    NSMutableArray<YKExtensionEntry *> *result = [NSMutableArray array];
    NSString *query = self.searchText.lowercaseString;
    for (YKExtensionEntry *entry in self.entries) {
        if ([self isKeiyoushiEntry:entry]) {
            if (![self keiyoushiEntryInstalled:entry]) { continue; }
        } else if (!entry.installed && !entry.bundled) {
            continue;
        }
        if (query.length &&
            ![entry.name.lowercaseString containsString:query] &&
            ![entry.displayName.lowercaseString containsString:query]) { continue; }
        [result addObject:entry];
    }
    [result sortUsingComparator:^NSComparisonResult(YKExtensionEntry *a, YKExtensionEntry *b) {
        return [a.displayName caseInsensitiveCompare:b.displayName];
    }];
    return result;
}

- (NSArray<YKExtensionEntry *> *)availableEntries {
    if (!self.showTanoshi) { return @[]; }
    NSMutableArray<YKExtensionEntry *> *result = [NSMutableArray array];
    NSString *query = self.searchText.lowercaseString;
    for (YKExtensionEntry *entry in self.entries) {
        BOOL browseOnly = [entry.sourceKind isEqualToString:@"keiyoushi"];
        if (!entry.hasIOSBuild && !browseOnly) { continue; }
        if (entry.installed || entry.bundled) { continue; }
        if (browseOnly && [self keiyoushiEntryInstalled:entry]) { continue; }
        if (query.length &&
            ![entry.name.lowercaseString containsString:query] &&
            ![entry.displayName.lowercaseString containsString:query] &&
            ![entry.summary.lowercaseString containsString:query]) { continue; }
        [result addObject:entry];
    }
    [result sortUsingComparator:^NSComparisonResult(YKExtensionEntry *a, YKExtensionEntry *b) {
        return [a.displayName caseInsensitiveCompare:b.displayName];
    }];
    return result;
}

- (NSArray<YKExtensionEntry *> *)allAvailableEntries {
    NSMutableArray<YKExtensionEntry *> *result = [NSMutableArray array];
    for (YKExtensionEntry *entry in self.entries) {
        if (!entry.hasIOSBuild || entry.installed || entry.bundled) { continue; }
        [result addObject:entry];
    }
    return result;
}

- (NSArray<YKExtensionEntry *> *)updateEntries {
    NSMutableArray<YKExtensionEntry *> *result = [NSMutableArray array];
    for (YKExtensionEntry *entry in self.entries) {
        if ([self entryHasUpdate:entry]) { [result addObject:entry]; }
    }
    return result;
}

- (void)reload {
    if (self.loading) { return; }
    self.loading = YES;
    self.loadError = nil;
    self.emptyLabel.hidden = YES;
    self.tableView.hidden = YES;
    [self.spinner startAnimating];

    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] loadCatalogForRepository:self.selectedRepository
                                               completion:^(NSArray<YKExtensionEntry *> *entries, NSString *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.loading = NO;
            [weakSelf.spinner stopAnimating];
            weakSelf.entries = entries ?: @[];
            weakSelf.loadError = error;
            [weakSelf refreshEmptyState];
            [weakSelf refreshUpdateAllState];
            [weakSelf.tableView reloadData];
        });
    }];
}

- (void)refreshEmptyState {
    NSInteger rows = 0;
    if (self.tab == 0) {
        rows = (NSInteger)[self installedEntries].count;
    } else {
        rows = (NSInteger)[self availableEntries].count;
    }
    BOOL empty = (rows == 0) && !self.loading;
    self.tableView.hidden = empty;
    self.emptyLabel.hidden = !empty;
    if (!empty) { return; }

    if (self.loadError) {
        self.emptyLabel.text = [NSString stringWithFormat:@"Could not load the repository.\n\n%@", self.loadError];
    } else if (self.tab == 0) {
        self.emptyLabel.text = @"No sources installed yet.\n\nOpen Add Source to install one from the catalog.";
    } else if (!self.showTanoshi) {
        self.emptyLabel.text = [NSString stringWithFormat:@"All (%@) sources are hidden.", [self currentOrigin]];
    } else if (self.searchText.length) {
        self.emptyLabel.text = @"No sources match your filter.";
    } else {
        self.emptyLabel.text = @"No available sources.";
    }
}

- (void)refreshUpdateAllState {
    NSUInteger count = [self updateEntries].count;
    self.updateAllItem.enabled = (count > 0) && !self.loading && !self.busyExtensionName && !self.bulkBusy;
    self.updateAllItem.title = count > 0
        ? [NSString stringWithFormat:@"Update all (%lu)", (unsigned long)count]
        : @"Update all";
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    self.searchText = searchText ?: @"";
    [self refreshEmptyState];
    [self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.tab == 0 ? 1 : 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.tab == 0) {
        return 1 + (NSInteger)[self installedEntries].count;
    }
    if (section == 0) { return 2; } // repository / add repository
    return 2 + (NSInteger)[self availableEntries].count; // install all / hide-show / entries
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (self.tab == 0) {
        return [NSString stringWithFormat:@"Installed (%lu)", (unsigned long)[self installedEntries].count];
    }
    if (section == 0) { return @"Repositories"; }
    if ([self isKeiyoushiRepository]) {
        return [NSString stringWithFormat:@"Keiyoushi extensions (%lu)", (unsigned long)[self availableEntries].count];
    }
    return [NSString stringWithFormat:@"Available sources (%lu)", (unsigned long)[self availableEntries].count];
}

- (UITableViewCell *)actionCellWithTitle:(NSString *)title inTableView:(UITableView *)tableView {
    static NSString *identifier = @"action";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        cell.backgroundColor = YKColorBackground();
        cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    }
    cell.textLabel.text = title;
    cell.textLabel.textColor = YKColorAccent();
    return cell;
}

- (NSString *)badgeTextForEntry:(YKExtensionEntry *)entry {
    NSMutableArray<NSString *> *badges = [NSMutableArray array];
    if ([self isKeiyoushiEntry:entry]) {
        if ([self keiyoushiEntryInstalled:entry]) { [badges addObject:@"Installed"]; }
    } else if (entry.installed) {
        [badges addObject:@"User-installed"];
    } else if (entry.bundled) {
        [badges addObject:@"Bundled"];
    }
    [badges addObject:[NSString stringWithFormat:@"(%@)", entry.sourceKind.length ? entry.sourceKind : @"tanoshi"]];
    if (entry.nsfw) { [badges addObject:@"NSFW"]; }
    for (NSString *language in entry.languages) {
        [badges addObject:[NSString stringWithFormat:@"(%@)", language]];
    }
    return [badges componentsJoinedByString:@" · "];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.tab == 0 && indexPath.row == 0) {
        if ([self isKeiyoushiRepository]) {
            UITableViewCell *cell = [self actionCellWithTitle:@"Keiyoushi JARs — remove each source from its row"
                                                 inTableView:tableView];
            cell.textLabel.textColor = YKColorSecondaryText();
            cell.textLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        UITableViewCell *cell = [self actionCellWithTitle:@"Uninstall all from Tanoshi" inTableView:tableView];
        cell.textLabel.textColor = YKColorDanger();
        return cell;
    }
    if (self.tab == 1 && indexPath.section == 0) {
        if (indexPath.row == 0) {
            NSString *label = self.selectedRepository.isDefault ? @"tanoshi-extension (default)" : self.selectedRepository.label;
            UITableViewCell *cell = [self actionCellWithTitle:
                [NSString stringWithFormat:@"Repository: %@", label] inTableView:tableView];
            cell.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightRegular];
            return cell;
        }
        return [self actionCellWithTitle:@"Add repository…" inTableView:tableView];
    }
    if (self.tab == 1 && indexPath.section == 1 && indexPath.row < 2) {
        if (indexPath.row == 0) {
            if ([self isKeiyoushiRepository]) {
                UITableViewCell *cell = [self actionCellWithTitle:@"Keiyoushi: Android APK extensions — browse-only on iOS"
                                                     inTableView:tableView];
                cell.textLabel.textColor = YKColorSecondaryText();
                cell.textLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                return cell;
            }
            return [self actionCellWithTitle:@"Install all from Tanoshi" inTableView:tableView];
        }
        NSString *origin = [self currentOrigin];
        return [self actionCellWithTitle:
                self.showTanoshi ? [NSString stringWithFormat:@"Hide (%@)", origin]
                                 : [NSString stringWithFormat:@"Show (%@)", origin]
                             inTableView:tableView];
    }

    NSInteger entryRow = indexPath.row - (self.tab == 0 ? 1 : 2);
    YKExtensionEntry *entry = (self.tab == 0)
        ? [self installedEntries][entryRow]
        : [self availableEntries][entryRow];

    static NSString *identifier = @"source";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.backgroundColor = YKColorBackground();
        cell.textLabel.textColor = YKColorPrimaryText();
        cell.detailTextLabel.textColor = YKColorSecondaryText();
        cell.detailTextLabel.numberOfLines = 2;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryView = [[UILabel alloc] init];
    }
    cell.textLabel.text = entry.displayName;
    cell.textLabel.alpha = entry.hasIOSBuild ? 1.0 : 0.45;
    NSString *badges = [self badgeTextForEntry:entry];
    if (self.tab == 0 && badges.length) {
        cell.detailTextLabel.text = badges;
    } else {
        cell.detailTextLabel.text = entry.summary.length ? entry.summary : entry.name;
    }
    cell.detailTextLabel.alpha = entry.hasIOSBuild ? 1.0 : 0.45;

    UILabel *status = (UILabel *)cell.accessoryView;
    status.text = [self statusTextForEntry:entry];
    status.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    status.textAlignment = NSTextAlignmentRight;
    [status sizeToFit];
    if (entry.disabled) {
        status.textColor = YKColorSecondaryText();
    } else if ([self entryHasUpdate:entry]) {
        status.textColor = YKColorWarning();
    } else if (entry.installed || entry.bundled || [self keiyoushiEntryInstalled:entry]) {
        status.textColor = YKColorSuccess();
    } else {
        status.textColor = YKColorSecondaryText();
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.busyExtensionName || self.bulkBusy) { return; }

    if (self.tab == 0 && indexPath.row == 0) {
        if (![self isKeiyoushiRepository]) { [self promptUninstallAll]; }
        return;
    }
    if (self.tab == 1 && indexPath.section == 0) {
        if (indexPath.row == 0) { [self showRepositoryPicker]; }
        else { [self promptAddRepository]; }
        return;
    }
    if (self.tab == 1 && indexPath.section == 1 && indexPath.row < 2) {
        if (indexPath.row == 0) {
            if (![self isKeiyoushiRepository]) { [self promptInstallAll]; }
        } else {
            self.showTanoshi = !self.showTanoshi;
            [self refreshEmptyState];
            [self.tableView reloadData];
        }
        return;
    }

    NSInteger entryRow = indexPath.row - (self.tab == 0 ? 1 : 2);
    YKExtensionEntry *entry = (self.tab == 0)
        ? [self installedEntries][entryRow]
        : [self availableEntries][entryRow];
    [self showEntrySheet:entry indexPath:indexPath];
}

- (void)showEntrySheet:(YKExtensionEntry *)entry indexPath:(NSIndexPath *)indexPath {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry.displayName
                                                                   message:entry.summary
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if ([self isKeiyoushiEntry:entry]) {
        if (entry.jarURL.length) {
            BOOL installed = [self keiyoushiEntryInstalled:entry];
            BOOL update = [self keiyoushiEntryUpdateAvailable:entry];
            NSString *title = installed ? (update ? @"Update" : @"Reinstall") : @"Install";
            [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                [self installKeiyoushiEntry:entry];
            }]];
        } else {
            [sheet addAction:[UIAlertAction actionWithTitle:@"No JAR build in this repository" style:UIAlertActionStyleCancel handler:nil]];
        }
        if ([self keiyoushiEntryInstalled:entry]) {
            [sheet addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
                [self removeKeiyoushiEntry:entry];
            }]];
        }
    } else if (entry.hasIOSBuild) {
        NSString *installTitle = entry.updateAvailable ? @"Update" : (entry.installed ? @"Reinstall" : @"Install");
        [sheet addAction:[UIAlertAction actionWithTitle:installTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [self installEntry:entry];
        }]];
    } else {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Android-only source" style:UIAlertActionStyleCancel handler:nil]];
    }
    if (entry.installed || entry.bundled) {
        BOOL disabled = entry.disabled;
        [sheet addAction:[UIAlertAction actionWithTitle:disabled ? @"Enable" : @"Disable"
                                                   style:UIAlertActionStyleDefault
                                                 handler:^(UIAlertAction *action) {
            [self setEntryEnabled:entry enabled:disabled];
        }]];
    }
    if (entry.installed) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [self removeEntry:entry];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:indexPath];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Single install / remove / enable

- (void)installEntry:(YKExtensionEntry *)entry {
    self.busyExtensionName = entry.name;
    [self refreshUpdateAllState];
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Installing"
                                                                     message:[NSString stringWithFormat:@"Downloading %@…", entry.displayName]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];

    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] installEntry:entry progress:nil completion:^(NSString *error) {
        weakSelf.busyExtensionName = nil;
        [progress dismissViewControllerAnimated:YES completion:^{
            if (error) {
                [weakSelf alert:@"Install failed" body:error];
            } else {
                [weakSelf alert:@"Installed"
                          body:[NSString stringWithFormat:@"%@ was installed. The server is reloading it.", entry.displayName]];
                [weakSelf reload];
            }
        }];
    }];
}

- (void)removeEntry:(YKExtensionEntry *)entry {
    self.busyExtensionName = entry.name;
    [self refreshUpdateAllState];
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] removeEntryNamed:entry.name completion:^(NSString *error) {
        weakSelf.busyExtensionName = nil;
        if (error) {
            [weakSelf alert:@"Remove failed" body:error];
        } else if (entry.bundled) {
            [weakSelf alert:@"Removed"
                      body:[NSString stringWithFormat:@"Your copy of %@ was removed; the built-in version is used again.", entry.displayName]];
        }
        [weakSelf reload];
    }];
}

- (void)setEntryEnabled:(YKExtensionEntry *)entry enabled:(BOOL)enabled {
    self.busyExtensionName = entry.name;
    [self refreshUpdateAllState];
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] setEntryEnabled:entry enabled:enabled completion:^(NSString *error) {
        weakSelf.busyExtensionName = nil;
        if (error) { [weakSelf alert:@"Could not update the source" body:error]; }
        [weakSelf reload];
    }];
}

#pragma mark - Tag pickers

- (void)promptInstallAll {
    NSArray<YKExtensionEntry *> *available = [self allAvailableEntries];
    NSMutableOrderedSet<NSString *> *tagSet = [NSMutableOrderedSet orderedSet];
    for (YKExtensionEntry *entry in available) {
        for (NSString *language in entry.languages) { [tagSet addObject:language]; }
    }
    NSArray<NSString *> *tags = [[tagSet array] sortedArrayUsingSelector:@selector(compare:)];
    if (tags.count == 0) {
        [self alert:@"Install all" body:@"All available sources are untagged, so they will all be installed."];
        [self installAllWithTags:[NSSet set]];
        return;
    }
    YKTagPickerViewController *picker = [[YKTagPickerViewController alloc]
        initWithTitle:@"Install all from Tanoshi?"
                 body:@"Pick the languages to install. Untagged sources are always included."
                 tags:tags
             selected:[NSSet setWithArray:tags]
    requiresSelection:NO
            onConfirm:^(NSSet<NSString *> *selected) {
        [self installAllWithTags:selected];
    }];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)installAllWithTags:(NSSet<NSString *> *)tags {
    NSMutableArray<YKExtensionEntry *> *targets = [NSMutableArray array];
    for (YKExtensionEntry *entry in [self allAvailableEntries]) {
        NSArray<NSString *> *languages = entry.languages;
        if (languages.count == 0) { [targets addObject:entry]; continue; } // untagged always included
        for (NSString *language in languages) {
            if ([tags containsObject:language]) { [targets addObject:entry]; break; }
        }
    }
    if (targets.count == 0) {
        [self alert:@"Nothing to install" body:@"No available source matches the selected language tags."];
        return;
    }
    if (self.bulkBusy) { return; }
    self.bulkBusy = YES;
    [self refreshCollapsedHeights];
    self.bulkProgressView.progress = 0;
    self.bulkLabel.text = [NSString stringWithFormat:@"Installing 1 / %lu · %@",
                           (unsigned long)targets.count, targets.firstObject.displayName];
    [self refreshUpdateAllState];

    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] installEntries:targets
                                       progress:^(NSUInteger index, NSUInteger total, NSString *name) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.bulkProgressView.progress = total > 0
                ? (double)MAX((NSInteger)index - 1, 0) / (double)total : 0;
            weakSelf.bulkLabel.text = [NSString stringWithFormat:@"Installing %lu / %lu · %@",
                                       (unsigned long)index, (unsigned long)total, name ?: @""];
        });
    } completion:^(NSUInteger installed, NSUInteger failed) {
        dispatch_async(dispatch_get_main_queue(), ^{
            weakSelf.bulkBusy = NO;
            [weakSelf refreshCollapsedHeights];
            NSString *body = failed
                ? [NSString stringWithFormat:@"Installed %lu source(s); %lu failed.",
                   (unsigned long)installed, (unsigned long)failed]
                : [NSString stringWithFormat:@"Installed %lu source(s). The server is reloading them.",
                   (unsigned long)installed];
            [weakSelf alert:failed ? @"Install finished" : @"Installed" body:body];
            [weakSelf reload];
        });
    }];
}

- (void)promptUninstallAll {
    NSArray<YKExtensionEntry *> *installed = [self installedEntries];
    if (installed.count == 0) {
        [self alert:@"Uninstall all" body:@"No sources are installed."];
        return;
    }
    NSMutableOrderedSet<NSString *> *tagSet = [NSMutableOrderedSet orderedSet];
    for (YKExtensionEntry *entry in installed) {
        for (NSString *language in entry.languages) { [tagSet addObject:language]; }
    }
    [tagSet addObject:[YKExtensionCatalog untaggedTag]];
    NSArray<NSString *> *tags = [tagSet array];
    YKTagPickerViewController *picker = [[YKTagPickerViewController alloc]
        initWithTitle:@"Uninstall all from Tanoshi?"
                 body:@"Pick the languages to uninstall. (notags) matches sources without a language tag."
                 tags:tags
             selected:[NSSet set]
    requiresSelection:YES
            onConfirm:^(NSSet<NSString *> *selected) {
        [self uninstallAllWithTags:selected];
    }];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:picker];
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)uninstallAllWithTags:(NSSet<NSString *> *)tags {
    if (tags.count == 0) { return; }
    NSMutableArray<YKExtensionEntry *> *targets = [NSMutableArray array];
    for (YKExtensionEntry *entry in [self installedEntries]) {
        NSArray<NSString *> *languages = entry.languages;
        if (languages.count == 0) {
            if ([tags containsObject:[YKExtensionCatalog untaggedTag]]) { [targets addObject:entry]; }
            continue;
        }
        for (NSString *language in languages) {
            if ([tags containsObject:language]) { [targets addObject:entry]; break; }
        }
    }
    if (targets.count == 0) {
        [self alert:@"Nothing to uninstall" body:@"No installed source matches the selected language tags."];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] uninstallEntries:targets completion:^(NSUInteger removed, NSUInteger disabled) {
        dispatch_async(dispatch_get_main_queue(), ^{
            NSString *body = [NSString stringWithFormat:@"Removed %lu source(s), disabled %lu built-in source(s).",
                              (unsigned long)removed, (unsigned long)disabled];
            [weakSelf alert:@"Uninstalled" body:body];
            [weakSelf reload];
        });
    }];
}

#pragma mark - Keiyoushi JARs

/// Downloads the extension's JVM JAR and hands it to the embedded JVM bridge.
- (void)installKeiyoushiEntry:(YKExtensionEntry *)entry {
    if (!entry.jarURL.length || !entry.packageName.length) {
        [self alert:@"Install failed" body:@"This extension has no JAR build in the repository."];
        return;
    }
    if (self.busyExtensionName) { return; }
    self.busyExtensionName = entry.name;
    [self refreshUpdateAllState];
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Installing"
                                                                     message:[NSString stringWithFormat:@"Downloading %@…", entry.displayName]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];

    __weak typeof(self) weakSelf = self;
    NSURL *url = [NSURL URLWithString:entry.jarURL];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        BOOL failed = error != nil || data.length == 0 ||
            ([response isKindOfClass:[NSHTTPURLResponse class]] &&
             (((NSHTTPURLResponse *)response).statusCode < 200 || ((NSHTTPURLResponse *)response).statusCode > 299));
        if (failed) {
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.busyExtensionName = nil;
                [progress dismissViewControllerAnimated:YES completion:^{
                    [weakSelf alert:@"Install failed" body:error.localizedDescription ?: @"Could not download the extension JAR"];
                }];
            });
            return;
        }
        NSString *temp = [NSTemporaryDirectory()
                          stringByAppendingPathComponent:[entry.packageName stringByAppendingString:@".jar"]];
        [data writeToFile:temp atomically:YES];
        [[YKKeiyoushiBridge shared] installJarAtPath:temp completion:^(NSString *installError) {
            dispatch_async(dispatch_get_main_queue(), ^{
                weakSelf.busyExtensionName = nil;
                [progress dismissViewControllerAnimated:YES completion:^{
                    if (installError) {
                        [weakSelf alert:@"Install failed" body:installError];
                    } else {
                        [[YKKeiyoushiBridge shared] recordInstalledVersion:entry.versionName
                                                                 forPackage:entry.packageName];
                        [weakSelf alert:@"Installed"
                                  body:[NSString stringWithFormat:@"%@ was installed. The JVM is loading it as a Keiyoushi source.", entry.displayName]];
                        [weakSelf reload];
                    }
                }];
            });
        }];
    }];
    [task resume];
}

- (void)removeKeiyoushiEntry:(YKExtensionEntry *)entry {
    NSString *path = [[YKKeiyoushiBridge shared] jarPathForPackage:entry.packageName];
    if (path) { [NSFileManager.defaultManager removeItemAtPath:path error:nil]; }
    [[YKKeiyoushiBridge shared] forgetInstalledPackage:entry.packageName];
    [[YKKeiyoushiBridge shared] reload];
    [self alert:@"Removed" body:[NSString stringWithFormat:@"%@ was removed.", entry.displayName]];
    [self reload];
}

#pragma mark - Update all

- (void)updateAll {
    if (self.busyExtensionName || self.loading || self.bulkBusy) { return; }
    NSArray<YKExtensionEntry *> *updates = [self updateEntries];
    if (!updates.count) {
        [self alert:@"Up to date" body:@"All installed sources are up to date."];
        return;
    }
    self.busyExtensionName = @"*";
    [self refreshUpdateAllState];
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Updating sources"
                                                                     message:[NSString stringWithFormat:@"Updating %lu source(s)…", (unsigned long)updates.count]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];
    NSMutableArray<YKExtensionEntry *> *tanoshiUpdates = [NSMutableArray array];
    NSMutableArray<YKExtensionEntry *> *keiyoushiUpdates = [NSMutableArray array];
    for (YKExtensionEntry *entry in updates) {
        if ([self isKeiyoushiEntry:entry]) { [keiyoushiUpdates addObject:entry]; }
        else { [tanoshiUpdates addObject:entry]; }
    }
    __weak typeof(self) weakSelf = self;
    void (^finish)(NSUInteger, NSUInteger) = ^(NSUInteger installed, NSUInteger failed) {
        weakSelf.busyExtensionName = nil;
        [progress dismissViewControllerAnimated:YES completion:^{
            NSString *body = failed
                ? [NSString stringWithFormat:@"Updated %lu source(s); %lu failed.", (unsigned long)installed, (unsigned long)failed]
                : [NSString stringWithFormat:@"Updated %lu source(s). The server is reloading them.", (unsigned long)installed];
            [weakSelf alert:failed ? @"Update finished" : @"Updated" body:body];
            [weakSelf reload];
        }];
    };
    void (^updateKeiyoushi)(NSUInteger) = ^(NSUInteger index) {
        if (index >= keiyoushiUpdates.count) {
            finish(tanoshiUpdates.count + keiyoushiUpdates.count, 0);
            return;
        }
        YKExtensionEntry *entry = keiyoushiUpdates[index];
        NSURL *url = [NSURL URLWithString:entry.jarURL ?: @""];
        [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error || !data.length) { updateKeiyoushi(index + 1); return; }
            NSString *temp = [NSTemporaryDirectory() stringByAppendingPathComponent:
                              [entry.packageName stringByAppendingString:@".jar"]];
            [data writeToFile:temp atomically:YES];
            [[YKKeiyoushiBridge shared] installJarAtPath:temp completion:^(NSString *installError) {
                if (!installError) {
                    [[YKKeiyoushiBridge shared] recordInstalledVersion:entry.versionName forPackage:entry.packageName];
                }
                updateKeiyoushi(index + 1);
            }];
        }] resume];
    };
    if (tanoshiUpdates.count) {
        [[YKExtensionCatalog shared] installEntries:tanoshiUpdates completion:^(NSUInteger installed, NSUInteger failed) {
            updateKeiyoushi(0);
        }];
    } else {
        updateKeiyoushi(0);
    }
}

#pragma mark - Repositories

- (void)showRepositoryPicker {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Extension repository"
                                                                   message:self.selectedRepository.catalogURL
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    for (YKRepository *repo in self.repositories) {
        NSString *title = repo.isDefault ? @"tanoshi-extension (default)" : repo.label;
        if (repo == self.selectedRepository) { title = [title stringByAppendingString:@"  ✓"]; }
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            self.selectedRepository = repo;
            [self reload];
        }]];
    }
    if (!self.selectedRepository.builtin) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove this repository" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [[YKExtensionCatalog shared] removeRepository:self.selectedRepository];
            self.repositories = [YKExtensionCatalog shared].repositories;
            self.selectedRepository = self.repositories.firstObject;
            [self reload];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.tableView;
    sheet.popoverPresentationController.sourceRect = [self.tableView rectForRowAtIndexPath:
        [NSIndexPath indexPathForRow:0 inSection:0]];
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)promptAddRepository {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Add repository"
                                                                   message:@"GitHub repository or a direct catalog .json URL."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"https://github.com/owner/repo";
        textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        textField.autocorrectionType = UITextAutocorrectionTypeNo;
        textField.keyboardType = UIKeyboardTypeURL;
        textField.textColor = YKColorPrimaryText();
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Add" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSString *input = alert.textFields.firstObject.text;
        UIAlertController *wait = [UIAlertController alertControllerWithTitle:@"Checking repository"
                                                                      message:nil
                                                               preferredStyle:UIAlertControllerStyleAlert];
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        [wait.view addSubview:spinner];
        spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [spinner.centerXAnchor constraintEqualToAnchor:wait.view.centerXAnchor],
            [spinner.bottomAnchor constraintEqualToAnchor:wait.view.bottomAnchor constant:-18],
        ]];
        [self presentViewController:wait animated:YES completion:^{
            __weak typeof(self) weakSelf = self;
            [[YKExtensionCatalog shared] addRepositoryFromInput:input completion:^(YKRepository *repository, NSString *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [wait dismissViewControllerAnimated:YES completion:^{
                        if (repository) {
                            weakSelf.repositories = [YKExtensionCatalog shared].repositories;
                            weakSelf.selectedRepository = repository;
                            [weakSelf reload];
                        } else {
                            [weakSelf alert:@"Repository" body:error ?: @"Could not add the repository"];
                        }
                    }];
                });
            }];
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Helpers

- (void)alert:(NSString *)title body:(NSString *)body {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:body
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
