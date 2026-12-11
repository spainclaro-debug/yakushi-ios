#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

static inline UIColor *YKColorBackground(void) {
    return [UIColor colorWithRed:0.043 green:0.051 blue:0.070 alpha:1.0];
}

static inline UIColor *YKColorCard(void) {
    return [UIColor colorWithRed:0.086 green:0.098 blue:0.125 alpha:1.0];
}

static inline UIColor *YKColorCardBorder(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.07];
}

static inline UIColor *YKColorPrimaryText(void) {
    return [UIColor colorWithRed:0.945 green:0.953 blue:0.973 alpha:1.0];
}

static inline UIColor *YKColorSecondaryText(void) {
    return [UIColor colorWithRed:0.62 green:0.65 blue:0.71 alpha:1.0];
}

static inline UIColor *YKColorAccent(void) {
    return [UIColor colorWithRed:0.42 green:0.72 blue:0.98 alpha:1.0];
}

static inline UIColor *YKColorSuccess(void) {
    return [UIColor colorWithRed:0.35 green:0.85 blue:0.55 alpha:1.0];
}

static inline UIColor *YKColorWarning(void) {
    return [UIColor colorWithRed:0.98 green:0.75 blue:0.32 alpha:1.0];
}

static inline UIColor *YKColorDanger(void) {
    return [UIColor colorWithRed:0.98 green:0.38 blue:0.42 alpha:1.0];
}

@interface YKCardView : UIView
@end

@interface YKStatusDotView : UIView
@property (nonatomic, strong) UIColor *dotColor;
@end

NS_ASSUME_NONNULL_END
