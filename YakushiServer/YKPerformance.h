#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Native half of the web UI's Performance Mode profile.
///
/// The web UI (Settings → Performance Mode) turns off glass/blur/animations,
/// follows the device theme and uses plain thumbnails on its own. This class
/// adds the parts a WKWebView cannot do: it raises the app's and the server's
/// scheduling priority, grants them a slightly larger jetsam (RAM) limit and
/// keeps the screen awake while Performance Mode is on, and reverts all of it
/// when the toggle goes off.
@interface YKPerformance : NSObject

/// Persisted Performance Mode state (mirrors the web UI's local storage).
@property (nonatomic, class, readonly) BOOL enabled;

/// Turns the native boost on or off and persists the choice.
+ (void)setEnabled:(BOOL)enabled;

/// Re-applies the current state (call after the server process starts so the
/// new child gets the boosted memory limit / priority as well).
+ (void)apply;

@end

NS_ASSUME_NONNULL_END
