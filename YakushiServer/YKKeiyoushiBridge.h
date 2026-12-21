#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Loopback HTTP bridge that exposes the embedded JVM's Tachiyomi/Keiyoushi
/// extension host to the Tanoshi server process.
///
/// The server reads `<plugins>/keiyoushi-bridge.json` for the port and calls
/// `/sources`, `/popular`, `/latest`, `/search`, `/manga`, `/chapters`,
/// `/pages` and `/image`. Keiyoushi JARs live in `<data>/keiyoushi`.
@interface YKKeiyoushiBridge : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly, getter=isRunning) BOOL running;
@property (nonatomic, readonly) NSInteger port;

/// Directory holding installed Keiyoushi extension JARs.
@property (nonatomic, readonly) NSString *jarsDirectory;

/// Loads the installed JARs into the JVM, starts the listener and writes the
/// server manifest. Idempotent.
- (BOOL)start;
/// Rescans the JAR directory: loads new JARs, unloads removed ones and
/// refreshes the source list.
- (void)reload;
/// Installs/replaces a JAR at its file path and reloads.
- (void)installJarAtPath:(NSString *)sourceJarPath
              completion:(void (^)(NSString *_Nullable error))completion;

/// Downloads the JAR at `jarURL`, installs it and records its version.
- (void)installJarFromURL:(NSString *)jarURL
              packageName:(NSString *)packageName
                  version:(nullable NSString *)version
               completion:(void (^)(NSString *_Nullable error))completion;

/// Downloads and installs several JARs, then reloads the JVM registry and the
/// server once. `items` entries use `jarURL`, `packageName`, `version`, `name`.
- (void)installJarsFromURLs:(NSArray<NSDictionary<NSString *, NSString *> *> *)items
                   progress:(void (^_Nullable)(NSUInteger index, NSUInteger total, NSString *name))progress
                 completion:(void (^)(NSUInteger installed, NSUInteger failed))completion;

/// Removes the installed JARs for `packageNames`, then reloads the JVM
/// registry and the server once.
- (void)removePackages:(NSArray<NSString *> *)packageNames
            completion:(void (^)(NSUInteger removed))completion;

/// Version records for installed Keiyoushi JARs (package name -> version).
- (NSDictionary<NSString *, NSString *> *)installedVersions;
- (void)recordInstalledVersion:(nullable NSString *)version forPackage:(NSString *)packageName;
- (void)forgetInstalledPackage:(NSString *)packageName;

/// Path of the installed JAR for a package, or nil when not installed.
- (nullable NSString *)jarPathForPackage:(NSString *)packageName;

@end

NS_ASSUME_NONNULL_END
