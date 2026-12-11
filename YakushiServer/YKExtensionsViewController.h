#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class YKRepository;

/// Browse extension repositories and install/remove sources.
@interface YKExtensionsViewController : UIViewController
/// Repository selected when the screen opens (used by the add-repository deep link).
@property (nonatomic, strong, nullable) YKRepository *initialRepository;
@end

NS_ASSUME_NONNULL_END
