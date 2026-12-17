#import "YKExtensionsViewController.h"
#import "YKExtensionCatalog.h"
#import "YKServerManager.h"
#import "YKTheme.h"

@interface YKExtensionsViewController () <UITableViewDataSource, UITableViewDelegate, UISearchResultsUpdating>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchController *searchController;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIButton *publishButton;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) NSArray<YKRepository *> *repositories;
@property (nonatomic, strong) YKRepository *selectedRepository;
@property (nonatomic, strong) NSArray<YKExtensionEntry *> *entries;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, copy) NSString *searchText;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL showAndroidOnly;
@property (nonatomic, copy) NSString *busyExtensionName;
@property (nonatomic, strong) UIBarButtonItem *updateAllItem;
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

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStylePlain];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.backgroundColor = YKColorBackground();
    self.tableView.separatorColor = YKColorCardBorder();
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = 64;
    [self.view addSubview:self.tableView];

    self.searchController = [[UISearchController alloc] initWithSearchResultsController:nil];
    self.searchController.searchResultsUpdater = self;
    self.searchController.obscuresBackgroundDuringPresentation = NO;
    self.searchController.searchBar.placeholder = @"Search sources";
    self.searchController.searchBar.tintColor = YKColorAccent();
    self.navigationItem.searchController = self.searchController;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
    self.definesPresentationContext = YES;

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds, 32, 0)];
    self.emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    self.emptyLabel.textColor = YKColorSecondaryText();
    self.emptyLabel.hidden = YES;
    [self.view addSubview:self.emptyLabel];

    self.publishButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.publishButton setTitle:@"How do I publish iOS builds?" forState:UIControlStateNormal];
    self.publishButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightMedium];
    [self.publishButton setTitleColor:YKColorAccent() forState:UIControlStateNormal];
    self.publishButton.hidden = YES;
    [self.publishButton addTarget:self action:@selector(showPublishHelp) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.publishButton];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color = YKColorAccent();
    self.spinner.hidesWhenStopped = YES;
    [self.view addSubview:self.spinner];

    self.repositories = [YKExtensionCatalog shared].repositories;
    self.selectedRepository = self.initialRepository ?: self.repositories.firstObject;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Repository"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(showRepositoryPicker)];
    self.navigationItem.leftBarButtonItem.tintColor = YKColorAccent();

    [self updateSubtitle];
    [self reload];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.spinner.center = CGPointMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2 - 40);
    self.emptyLabel.frame = CGRectMake(24, CGRectGetMidY(self.view.bounds) - 160,
                                       self.view.bounds.size.width - 48, 240);
    self.publishButton.frame = CGRectMake(24, CGRectGetMidY(self.view.bounds) + 70,
                                          self.view.bounds.size.width - 48, 32);
}

#pragma mark - Data

- (void)updateSubtitle {
    NSString *label = self.selectedRepository.isDefault ? @"Default repository" : self.selectedRepository.label;
    UILabel *subtitle = [[UILabel alloc] init];
    subtitle.text = label;
    subtitle.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
    subtitle.textColor = YKColorSecondaryText();
    subtitle.textAlignment = NSTextAlignmentCenter;
    [subtitle sizeToFit];
    self.navigationItem.titleView = ({
        UILabel *title = [[UILabel alloc] init];
        title.text = @"Sources";
        title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        title.textColor = YKColorPrimaryText();
        title.textAlignment = NSTextAlignmentCenter;
        [title sizeToFit];

        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[title, subtitle]];
        stack.axis = UILayoutConstraintAxisVertical;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 0;
        stack;
    });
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

- (NSUInteger)updatesAvailable {
    NSUInteger count = 0;
    for (YKExtensionEntry *entry in self.entries) {
        if (entry.updateAvailable && entry.hasIOSBuild) { count++; }
    }
    return count;
}

- (void)refreshUpdateAllState {
    NSUInteger count = self.updatesAvailable;
    self.updateAllItem.enabled = (count > 0) && !self.loading && !self.busyExtensionName;
    self.updateAllItem.title = count > 0
        ? [NSString stringWithFormat:@"Update all (%lu)", (unsigned long)count]
        : @"Update all";
}

/// Updates every installed source whose catalog build differs, then restarts
/// the server once and refreshes the list (so the badges become "Latest").
- (void)updateAll {
    if (self.busyExtensionName || self.loading) { return; }
    NSMutableArray<YKExtensionEntry *> *updates = [NSMutableArray array];
    for (YKExtensionEntry *entry in self.entries) {
        if (entry.updateAvailable && entry.hasIOSBuild) { [updates addObject:entry]; }
    }
    if (!updates.count) {
        [self alert:@"Up to date" body:@"All installed sources are up to date."];
        return;
    }
    self.busyExtensionName = @"*";
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:@"Updating sources"
                                                                     message:[NSString stringWithFormat:@"Updating %lu source(s)…", (unsigned long)updates.count]
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:progress animated:YES completion:nil];
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] installEntries:updates
                                      completion:^(NSUInteger installed, NSUInteger failed) {
        weakSelf.busyExtensionName = nil;
        [progress dismissViewControllerAnimated:YES completion:^{
            NSString *title = failed ? @"Update finished" : @"Updated";
            NSString *body = failed
                ? [NSString stringWithFormat:@"Updated %lu source(s); %lu failed.", (unsigned long)installed, (unsigned long)failed]
                : [NSString stringWithFormat:@"Updated %lu source(s). The server is reloading them.", (unsigned long)installed];
            [weakSelf alert:title body:body];
            [weakSelf reload];
        }];
    }];
}

- (void)refreshEmptyState {
    NSUInteger iosCount = 0;
    for (YKExtensionEntry *entry in self.entries) { if (entry.hasIOSBuild) { iosCount++; } }
    BOOL empty = (self.filteredEntries.count == 0);
    self.tableView.hidden = empty;
    self.emptyLabel.hidden = !empty;
    self.publishButton.hidden = !(empty && !self.loadError && iosCount == 0);
    if (!empty) { return; }

    if (self.loadError) {
        self.emptyLabel.text = [NSString stringWithFormat:@"Could not load the repository.\n\n%@", self.loadError];
    } else if (iosCount == 0) {
        self.emptyLabel.text = [NSString stringWithFormat:
            @"This repository publishes %lu Android-only sources and no iOS builds.\n\n"
             "An iOS server can only load arm64 Mach-O dylibs, so those .so files cannot be used here.\n\n"
             "Publish the `ios/extensions/` folder generated by the Yakushi iOS port to make these "
             "sources installable, or add a repository that already ships iOS builds.",
            (unsigned long)self.entries.count];
    } else {
        self.emptyLabel.text = @"No sources match your search.";
    }
}

- (NSArray<YKExtensionEntry *> *)filteredEntries {
    NSString *query = self.searchText.lowercaseString;
    NSMutableArray<YKExtensionEntry *> *result = [NSMutableArray array];
    for (YKExtensionEntry *entry in self.entries) {
        if (!entry.hasIOSBuild && !self.showAndroidOnly) { continue; }
        if (query.length &&
            ![entry.name.lowercaseString containsString:query] &&
            ![entry.displayName.lowercaseString containsString:query]) {
            continue;
        }
        [result addObject:entry];
    }
    [result sortUsingComparator:^NSComparisonResult(YKExtensionEntry *a, YKExtensionEntry *b) {
        if (a.installed != b.installed) { return a.installed ? NSOrderedAscending : NSOrderedDescending; }
        if (a.hasIOSBuild != b.hasIOSBuild) { return a.hasIOSBuild ? NSOrderedAscending : NSOrderedDescending; }
        return [a.displayName caseInsensitiveCompare:b.displayName];
    }];
    return result;
}

- (void)updateSearchResultsForSearchController:(UISearchController *)searchController {
    self.searchText = searchController.searchBar.text ?: @"";
    [self refreshEmptyState];
    [self.tableView reloadData];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredEntries.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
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
    YKExtensionEntry *entry = self.filteredEntries[indexPath.row];
    cell.textLabel.text = entry.displayName;
    cell.textLabel.alpha = entry.hasIOSBuild ? 1.0 : 0.45;
    cell.detailTextLabel.text = entry.summary.length ? entry.summary : entry.name;
    cell.detailTextLabel.alpha = entry.hasIOSBuild ? 1.0 : 0.45;

    UILabel *status = (UILabel *)cell.accessoryView;
    status.text = entry.statusText;
    status.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    status.textAlignment = NSTextAlignmentRight;
    [status sizeToFit];
    if (entry.updateAvailable) {
        status.textColor = YKColorWarning();
    } else if (entry.installed) {
        status.textColor = YKColorSuccess();
    } else if (entry.bundled) {
        status.textColor = YKColorAccent();
    } else if (entry.hasIOSBuild) {
        status.textColor = YKColorSecondaryText();
    } else {
        status.textColor = YKColorSecondaryText();
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    YKExtensionEntry *entry = self.filteredEntries[indexPath.row];

    if (!entry.hasIOSBuild) {
        [self alert:@"Android-only source"
                body:[NSString stringWithFormat:
                      @"%@ is published only as an Android .so build. The iOS server needs an arm64 Mach-O dylib, so it cannot be installed from this repository.", entry.displayName]];
        return;
    }
    if (self.busyExtensionName) { return; }

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:entry.displayName
                                                                   message:entry.summary
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    NSString *installTitle = entry.updateAvailable ? @"Update" : (entry.installed ? @"Reinstall" : @"Install");
    [sheet addAction:[UIAlertAction actionWithTitle:installTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self installEntry:entry];
    }]];
    if (entry.installed) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [self removeEntry:entry];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = tableView;
    sheet.popoverPresentationController.sourceRect = [tableView rectForRowAtIndexPath:indexPath];
    [self presentViewController:sheet animated:YES completion:nil];
}

#pragma mark - Install / remove

- (void)installEntry:(YKExtensionEntry *)entry {
    self.busyExtensionName = entry.name;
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
    __weak typeof(self) weakSelf = self;
    [[YKExtensionCatalog shared] removeEntryNamed:entry.name completion:^(NSString *error) {
        weakSelf.busyExtensionName = nil;
        if (error) {
            [weakSelf alert:@"Remove failed" body:error];
        } else if (entry.bundled) {
            [weakSelf alert:@"Removed"
                      body:[NSString stringWithFormat:@"Your copy of %@ was removed; the built-in version is used again after the restart.", entry.displayName]];
        }
        [weakSelf reload];
    }];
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
            [self updateSubtitle];
            [self reload];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Add repository…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [self promptAddRepository];
    }]];
    if (!self.selectedRepository.isDefault) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Remove this repository" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [[YKExtensionCatalog shared] removeRepository:self.selectedRepository];
            self.repositories = [YKExtensionCatalog shared].repositories;
            self.selectedRepository = self.repositories.firstObject;
            [self updateSubtitle];
            [self reload];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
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
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        [spinner startAnimating];
        UIAlertController *wait = [UIAlertController alertControllerWithTitle:@"Checking repository"
                                                                      message:nil
                                                               preferredStyle:UIAlertControllerStyleAlert];
        [wait.view addSubview:spinner];
        spinner.translatesAutoresizingMaskIntoConstraints = NO;
        [NSLayoutConstraint activateConstraints:@[
            [spinner.centerXAnchor constraintEqualToAnchor:wait.view.centerXAnchor],
            [spinner.bottomAnchor constraintEqualToAnchor:wait.view.bottomAnchor constant:-18],
        ]];
        [self presentViewController:wait animated:YES completion:nil];

        __weak typeof(self) weakSelf = self;
        [[YKExtensionCatalog shared] addRepositoryFromInput:input completion:^(YKRepository *repository, NSString *error) {
            [wait dismissViewControllerAnimated:YES completion:^{
                if (repository) {
                    weakSelf.repositories = [YKExtensionCatalog shared].repositories;
                    weakSelf.selectedRepository = repository;
                    [weakSelf updateSubtitle];
                    [weakSelf reload];
                } else {
                    [weakSelf alert:@"Could not add repository" body:error ?: @"Unknown error"];
                }
            }];
        }];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Help

- (void)showPublishHelp {
    NSString *message =
        @"iOS can only load arm64 Mach-O dylibs, not Android .so files.\n\n"
         "1. Build the extension crates for aarch64-apple-ios (or use the iOS builds "
         "generated by the Yakushi iOS port: build/ios-plugins-repo).\n\n"
         "2. Generate the catalog:\n"
         "python3 ios/tools/make_ios_repo.py --repo <tanoshi-extension> "
         "--plugins build/ios-plugins-repo --out <tanoshi-extension>/ios/extensions\n\n"
         "3. Commit and push ios/extensions/ (index.json + plugins/*.dylib).\n\n"
         "The app then finds ios/extensions/index.json automatically and offers the "
         "iOS builds in this screen.";
    [self alert:@"Publishing iOS builds" body:message];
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
