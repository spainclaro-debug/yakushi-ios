#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One extension listed in a Tanoshi extension catalog (`index.json`).
///
/// Catalogs are JSON documents shaped like
/// `{"version":1,"extensions":[{"name":"mangadex","url":"…","sha256":"…"}]}`.
/// A catalog may additionally carry an `"ios"` object with `url`, `sha256`
/// and `size` for the arm64 iOS build of that extension. `url`/`sha256` stay
/// the Android build, so old catalogs keep working.
@interface YKExtensionEntry : NSObject

@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy, nullable) NSString *url;
@property (nonatomic, copy, nullable) NSString *sha256;
@property (nonatomic, assign) long long size;
@property (nonatomic, copy, nullable) NSString *iosURL;
@property (nonatomic, copy, nullable) NSString *iosSHA256;
@property (nonatomic, assign) long long iosSize;
@property (nonatomic, copy) NSString *repositoryLabel;

/// Origin of the entry: `"tanoshi"` for Tanoshi dylib catalogs, `"keiyoushi"`
/// for Keiyoushi/Tachiyomi APK catalogs (browsable on iOS, but the Android
/// extensions cannot run on the iPhone).
@property (nonatomic, copy) NSString *sourceKind;
/// Package name (Keiyoushi entries), e.g. `eu.kanade.tachiyomi.extension.en.mangadex`.
@property (nonatomic, copy, nullable) NSString *packageName;
/// Extension version name (Keiyoushi entries).
@property (nonatomic, copy, nullable) NSString *versionName;
/// Yes when the Keiyoushi extension is flagged NSFW/mixed.
@property (nonatomic, assign) BOOL nsfw;
/// Number of sources included in a Keiyoushi extension bundle.
@property (nonatomic, assign) NSUInteger sourceCount;
/// JVM class JAR published for a Keiyoushi extension (field 501 of index.pb).
@property (nonatomic, copy, nullable) NSString *jarURL;
/// Icon URL published for a Keiyoushi extension.
@property (nonatomic, copy, nullable) NSString *iconURL;

/// Yes when this entry has an installable arm64 iOS build.
@property (nonatomic, readonly) BOOL hasIOSBuild;
/// Yes when the extension ships inside the app bundle.
@property (nonatomic, readonly) BOOL bundled;
/// Yes when a user-installed copy exists in the plugins directory.
@property (nonatomic, readonly) BOOL installed;
/// Yes when the installed dylib differs from the catalog's current iOS build
/// (same SHA-256 comparison the Android app uses).
@property (nonatomic, readonly) BOOL updateAvailable;
/// Language tags parsed from the catalog description, e.g. "(en)" -> ["en"].
/// Empty for untagged sources.
@property (nonatomic, readonly) NSArray<NSString *> *languages;
/// Yes when the source is listed in the plugins/.tanoshi-disabled marker.
@property (nonatomic, readonly) BOOL disabled;
@property (nonatomic, readonly) NSString *statusText;

@end

/// An extension repository: a JSON catalog reachable over HTTPS (or plain HTTP
/// on a private LAN address).
@interface YKRepository : NSObject
@property (nonatomic, copy) NSString *catalogURL;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, assign) BOOL isDefault;
/// Yes when this is a built-in repository (cannot be removed).
@property (nonatomic, assign) BOOL builtin;
/// Yes when the catalog is a Keiyoushi/Tachiyomi APK index (Android-only
/// extensions): the iOS app can list it but cannot install its extensions.
@property (nonatomic, assign) BOOL keiyoushi;
@end

/// Loads catalogs, installs/uninstalls extensions into the server's plugins
/// directory and restarts the server so the change takes effect.
@interface YKExtensionCatalog : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) NSArray<YKRepository *> *repositories;
@property (nonatomic, readonly) NSArray<NSString *> *bundledNames;
@property (nonatomic, readonly) NSArray<NSString *> *installedNames;

/// Adds a repository from a GitHub link, a catalog `.json` URL, or a bare
/// `owner/repo`. Validates it by fetching the catalog.
- (void)addRepositoryFromInput:(NSString *)input
                    completion:(void (^)(YKRepository *_Nullable repository, NSString *_Nullable error))completion;

- (void)removeRepository:(YKRepository *)repository;

/// Fetches and parses the catalog for `repository`.
- (void)loadCatalogForRepository:(YKRepository *)repository
                      completion:(void (^)(NSArray<YKExtensionEntry *> *_Nullable entries,
                                           NSString *_Nullable error))completion;

/// Downloads, verifies, signs (ldid) and installs the entry as
/// `<plugins>/<name>.dylib`. Calls back on the main thread.
- (void)installEntry:(YKExtensionEntry *)entry
            progress:(void (^_Nullable)(double fraction))progress
          completion:(void (^)(NSString *_Nullable error))completion;

/// Resolves `repositoryInput` (GitHub link or catalog URL; nil = default
/// repository), finds `name` in its catalog and installs it.
- (void)installSourceNamed:(NSString *)name
           repositoryInput:(nullable NSString *)repositoryInput
                completion:(void (^)(NSString *_Nullable error))completion;

/// Installs every source whose name/display name matches one of `names`, then
/// restarts the server once. Used to restore a backup that references sources
/// this device does not have installed yet.
- (void)installSourcesMatchingNames:(NSArray<NSString *> *)names
                         completion:(void (^)(NSString *_Nullable error))completion;

/// Installs the given catalog entries sequentially (used by Update all) and
/// restarts the server once when at least one was written.
- (void)installEntries:(NSArray<YKExtensionEntry *> *)entries
            completion:(void (^)(NSUInteger installed, NSUInteger failed))completion;

/// Installs the entries sequentially, reporting the 1-based progress
/// (index/total/display name) before each download, and hot-reloads the
/// server once when at least one was written.
- (void)installEntries:(NSArray<YKExtensionEntry *> *)entries
              progress:(void (^_Nullable)(NSUInteger index, NSUInteger total, NSString *name))progress
            completion:(void (^)(NSUInteger installed, NSUInteger failed))completion;

/// Removes the user-installed files for `names` and reloads the server once.
- (void)removeEntriesNamed:(NSArray<NSString *> *)names
                completion:(void (^)(NSUInteger removed, NSUInteger failed))completion;

/// Bulk uninstall: removes user-installed copies and disables built-in sources
/// (via the .tanoshi-disabled marker), then reloads the server once.
- (void)uninstallEntries:(NSArray<YKExtensionEntry *> *)entries
              completion:(void (^)(NSUInteger removed, NSUInteger disabled))completion;

/// The normalized names listed in plugins/.tanoshi-disabled.
- (NSSet<NSString *> *)disabledNames;

/// Enables or disables an installed source by editing the .tanoshi-disabled
/// marker (the server skips listed plugins on the next load).
- (void)setEntryEnabled:(YKExtensionEntry *)entry
                enabled:(BOOL)enabled
             completion:(void (^)(NSString *_Nullable error))completion;

/// Language tags parsed from a catalog description, e.g. "(en) (ja)".
+ (NSArray<NSString *> *)languageTagsFromSummary:(nullable NSString *)summary;
/// Tag shown for sources without a language tag in the tag pickers.
+ (NSString *)untaggedTag;

/// Removes a user-installed extension file.
- (void)removeEntryNamed:(NSString *)name completion:(void (^)(NSString *_Nullable error))completion;

/// The repository whose catalog URL is `catalogURL` (nil when unknown).
- (nullable YKRepository *)repositoryForURL:(NSString *)catalogURL;
/// Remembers the repository the user last selected in the Sources screen.
- (void)rememberSelectedRepositoryURL:(nullable NSString *)catalogURL;
- (nullable NSString *)rememberedSelectedRepositoryURL;

@end

NS_ASSUME_NONNULL_END
