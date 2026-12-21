#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Owns the embedded OpenJDK Mobile Zero VM and the Tachiyomi/Mihon extension
/// host (tachiaz-extension-host.jar) used for Keiyoushi extension JARs.
///
/// The VM is created once per process and never destroyed (OpenJDK does not
/// support reliable in-process re-creation). Requests are UTF-8 JSON sent to
/// `app.tachiaz.runtime.ExtensionHost.dispatch`.
@interface YKJVM : NSObject

+ (instancetype)shared;

/// Yes when the VM has been started.
@property (nonatomic, readonly, getter=isRunning) BOOL running;
/// Yes when the bundled runtime resources are present.
@property (nonatomic, readonly, getter=isAvailable) BOOL available;
/// Directory holding the user's JVM home (cookies, extension state).
@property (nonatomic, readonly) NSString *jvmHome;

/// Starts the VM (idempotent). Safe to call from any thread but returns only
/// after the VM is up.
- (BOOL)startWithError:(NSError **)error;
/// Sends one extension-host request. Returns the raw JSON response.
- (nullable NSString *)dispatchJSON:(NSString *)request error:(NSError **)error;
/// Sends one request and returns the parsed response object.
- (nullable NSDictionary *)dispatchOperation:(NSString *)operation
                                   arguments:(nullable NSDictionary<NSString *, NSString *> *)arguments
                                       error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
