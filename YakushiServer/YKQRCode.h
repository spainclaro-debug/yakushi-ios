#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Renders `text` as a QR code using the bundled Nayuki encoder.
/// CoreImage is deliberately avoided: its GPU context crashes on this
/// jailbroken iOS 15 build.
FOUNDATION_EXPORT UIImage *_Nullable YKQRCodeImage(NSString *text, CGFloat pixelSize);

NS_ASSUME_NONNULL_END
