#import "YKLogViewController.h"
#import "YKServerManager.h"
#import "YKTheme.h"

@interface YKLogViewController ()
@property (nonatomic, strong) UITextView *textView;
@end

@implementation YKLogViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Server log";
    self.view.backgroundColor = YKColorBackground();
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationController.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: YKColorPrimaryText()};

    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"Refresh" style:UIBarButtonItemStylePlain target:self action:@selector(refresh)],
        [[UIBarButtonItem alloc] initWithTitle:@"Clear" style:UIBarButtonItemStylePlain target:self action:@selector(clear)],
    ];
    self.navigationItem.rightBarButtonItems.firstObject.tintColor = YKColorAccent();
    self.navigationItem.rightBarButtonItems.lastObject.tintColor = YKColorSecondaryText();

    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.backgroundColor = YKColorBackground();
    self.textView.textColor = [UIColor colorWithRed:0.78 green:0.84 blue:0.90 alpha:1.0];
    self.textView.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightRegular];
    self.textView.editable = NO;
    self.textView.alwaysBounceVertical = YES;
    self.textView.contentInset = UIEdgeInsetsMake(12, 12, 12, 12);
    self.textView.textContainerInset = UIEdgeInsetsZero;
    [self.view addSubview:self.textView];

    [self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
}

- (void)refresh {
    NSString *tail = [[YKServerManager shared] logTailWithMaximumLength:200 * 1024];
    if (tail.length == 0) {
        tail = @"(no server output yet)";
    }
    self.textView.text = tail;
    if (self.textView.text.length > 0) {
        NSRange end = NSMakeRange(self.textView.text.length - 1, 1);
        [self.textView scrollRangeToVisible:end];
    }
}

- (void)clear {
    [[YKServerManager shared] clearLog];
    [self refresh];
}

@end
