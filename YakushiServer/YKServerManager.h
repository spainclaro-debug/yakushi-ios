#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Posted on the main thread when the server state or port changes.
extern NSString *const YKServerStateDidChangeNotification;

typedef NS_ENUM(NSInteger, YKServerState) {
    YKServerStateStopped = 0,
    YKServerStateStarting,
    YKServerStateRunning,
    YKServerStateFailed,
};

/// Owns the bundled Tanoshi server process: data directory, config.yml,
/// plugin staging, process supervision and readiness probing.
@interface YKServerManager : NSObject

@property (nonatomic, readonly) YKServerState state;
@property (nonatomic, readonly) NSInteger port;
/// PID of the running tanoshi server process (0 when stopped).
@property (nonatomic, readonly) pid_t serverPID;
@property (nonatomic, readonly) NSString *dataDirectory;
@property (nonatomic, readonly) NSString *configPath;
@property (nonatomic, readonly) NSString *logPath;
@property (nonatomic, readonly) NSString *binaryPath;
@property (nonatomic, readonly) NSString *pluginsDirectory;

/// Notified on the main thread whenever the state or port changes.
@property (nonatomic, copy, nullable) void (^stateChangedHandler)(void);

+ (instancetype)shared;

- (void)start;
- (void)stop;
- (void)restart;
/// POSTs /api/extensions/reload on the running server (Android parity).
- (void)reloadExtensionsWithCompletion:(void (^_Nullable)(BOOL ok))completion;

- (BOOL)isRunning;
- (BOOL)isStarting;

/// http://127.0.0.1:<port>/ (always available).
- (NSString *)serverURL;
/// http://<lan-ip>:<port>/ ; nil when the device has no LAN IPv4 address.
- (nullable NSString *)lanURL;
- (NSString *)lanAddress;

- (NSString *)logTailWithMaximumLength:(NSUInteger)maximumLength;
- (void)clearLog;

/// Deletes the Tanoshi database, plugins and downloads. The server must be
/// stopped first; the manager restarts it afterwards when it was running.
- (void)resetServerData;

- (BOOL)keepAliveInBackground;
- (void)setKeepAliveInBackground:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
