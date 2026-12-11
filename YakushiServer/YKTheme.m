#import "YKTheme.h"

@implementation YKCardView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = YKColorCard();
        self.layer.cornerRadius = 18;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = YKColorCardBorder().CGColor;
        self.translatesAutoresizingMaskIntoConstraints = NO;
    }
    return self;
}

@end

@implementation YKStatusDotView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        [self.widthAnchor constraintEqualToConstant:10].active = YES;
        [self.heightAnchor constraintEqualToConstant:10].active = YES;
        self.layer.cornerRadius = 5;
        self.dotColor = YKColorSecondaryText();
    }
    return self;
}

- (void)setDotColor:(UIColor *)dotColor {
    _dotColor = dotColor;
    self.backgroundColor = dotColor;
    self.layer.shadowColor = dotColor.CGColor;
    self.layer.shadowRadius = 6;
    self.layer.shadowOpacity = 0.6;
    self.layer.shadowOffset = CGSizeZero;
}

@end
