# Yakushi Server for iOS

A native iOS port of the **Yakushi server app** — the Tanoshi manga server and
the Yakushi web UI running entirely on an iPhone, serving the library to any
browser on the local network.

This is the iOS counterpart of the Android APK in
[spainclaro-debug/Yakushi](https://github.com/spainclaro-debug/Yakushi). The
Android app bundles `libtanoshi.so` and starts it as a child process; this port
keeps exactly the same design: the app bundles the real `tanoshi` server as an
arm64 Mach-O executable, `posix_spawn`s it from the app bundle, and shows the
server's web UI in a `WKWebView`.

* **Minimum iOS version:** 15.0 (`MinimumOSVersion` = 15.0.0)
* **Architecture:** arm64
* **Verified on:** iPhone 7 Plus (`iPhone9,4`, A10), iOS 15.8.8 (19H422),
  palera1n rootless + TrollStore
* **Bundle identifier:** `dev.spainclaro.yakushi.server`
* **Extensions:** [spainclaro-debug/tanoshi-extension](https://github.com/spainclaro-debug/tanoshi-extension)
  (Android `.so` **and** iOS `.dylib` builds, 449 sources)

| Server sheet | Sources from a repository |
| --- | --- |
| ![Server sheet](docs/iphone-server-sheet.png) | ![Sources](docs/iphone-sources-github.png) |

## What's new in 1.5.2

* **The selected repository is remembered.** Going back to the server page and
  reopening Sources now restores the last repository (Keiyoushi stays selected);
  user-added repositories are persisted as before.
* **Hide/Show only hides the source list.** The repository rows and the
  Install-all / Hide-Show controls stay on screen, and a message row explains
  that the sources are hidden — there is always a way to show them again.
* **Install all for both origins.** "Install all from Tanoshi" and "Install all
  from Keiyoushi" open a language-tag picker that now includes a **(no tag)**
  option; untagged sources are installed when it is selected. Keiyoushi bulk
  installs download every matching JAR and reload the JVM/server once.
* **Uninstall all with tags.** "Uninstall all from Tanoshi" / "Uninstall all from
  Keiyoushi" open a tag picker listing the installed sources' language tags
  (including `(all)`) plus **(no tag)**; only the selected tags are removed.
  Keiyoushi JARs are deleted and the JVM/server reloaded in one go.
* Keiyoushi entries no longer say "Android APK (browse-only on iOS)" — they are
  JVM JARs and installable; the long MangaDex language list is capped at
  `( … ) +N`.

## What's new in 1.5.1

* **zstd responses work.** TachiyomiX 1.6 extensions install OkHttp's zstd
  decompressor unconditionally; the pure-Java Aircompressor needs
  `sun.misc.Unsafe`, which the java.base-only OpenJDK 27 image lacks. A small
  `sun.misc.Unsafe` bootclasspath shim (`vendor/jvm/unsafe-shim`, delegates to
  `jdk.internal.misc.Unsafe`) is now bundled, so extensions such as AllManga
  decompress their responses.
* **Deep link install:** `yakisiserver://keiyoushi-install?name=<extension>`
  installs a Keiyoushi JAR (download → JVM load → server reload), and the
  Sources screen Install/Update buttons use the same bridge path.

## What's new in 1.5.0

* **Keiyoushi/Tachiyomi extensions now run on iOS.** The app embeds **OpenJDK Mobile Zero**
  (the official `openjdk-mobile/ios-tools` snapshot) together with the open-source
  Tachiyomi extension host and Suwayomi AndroidCompat shims from
  [TachiyomiAZ](https://github.com/az4521/TachiyomiAZ) / `tachiyomiazios`, and loads
  the **JVM JAR** builds that Keiyoushi publishes (`jarUrl`, field 501 of `index.pb`).
* **Server bridge.** A loopback HTTP bridge (`YKKeiyoushiBridge`) inside the app exposes
  the extension host; the Rust server registers every Keiyoushi source as a
  `keiyoushi` source (`Source.sourceKind`), so the web UI lists them with the
  `(keiyoushi)` tag and the app's Sources screen shows them alongside the Tanoshi
  dylib sources. Browse, search, manga details, chapters, pages and images all work
  (verified with MangaDex and Asura Scans on an iPhone 7 Plus).
* **Install from the Keiyoushi repository.** The Sources screen downloads an
  extension's JAR, stores it in `<data>/keiyoushi` and reloads the JVM; the Installed
  tab lists installed Keiyoushi extensions, supports Update / Reinstall / Remove, and
  **Update all** handles both kinds.
* **JVM setup** (`tools/fetch_jvm_runtime.py`): downloads the prebuilt OpenJDK
  framework and matching Java 27 `java.base` image plus the TachiyomiAZ extension host,
  mobile shims and AndroidCompat JARs. The runtime is not committed (~85 MB); the app
  starts the VM once per process and the VM's `java.home` is the bundle's
  `lib` symlink to `java_bundle`.
* The earlier browse-only Keiyoushi behaviour is superseded: the `index.pb` parser now
  reads the `jarUrl` and icon URL as well.

## What's new in 1.4.0

* **Keiyoushi/Tachiyomi repository support (catalogue browsing).** The iOS app can
  read Keiyoushi's protobuf `index.pb` (gzip'd, Mihon 0.20+ `index.proto`) and
  the legacy Keiyoushi/Tachiyomi JSON indexes (`index.json`, `index.min.json`,
  `extensionList`). A built-in **keiyoushi/extensions** repository
  (`https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb`) is
  listed next to tanoshi-extension, and any other Keiyoushi-compatible
  repository can be added from its GitHub link or `.pb`/`.json` URL.
  Extensions show their `(keiyoushi)` origin, language tags, version,
  extension-lib and NSFW flag, and are listed as **Android only**.
* **Extending the catalogue is browse-only on iOS by design**: Keiyoushi
  extensions are Android APK/DEX bytecode (`DexClassLoader`, `PackageManager`,
  Android framework) and there is no Android/JVM runtime on the iPhone, so
  they cannot be installed or executed. Tanoshi `.dylib` extensions (the
  `tanoshi-extension` repository, ported from Keiyoushi sources) remain the
  installable sources on iOS.
* The Add Source tab names its origin toggle after the selected repository
  (`Hide/Show (keiyoushi)`), and installing a repository via deep link opens
  the Add Source tab.

## What's new in 1.3.0

* **Android 0.16.21 web UI.** Source origin tags **(tanoshi)** next to the language
  tags in the catalogue sidebar, source lists, manga page and migration lists;
  the filter modal's group/sort options stack vertically (no more one long
  horizontal row); the source sidebar DOM ownership / dominator class-token
  crash is fixed.
* **Server GraphQL additions:** `Source.languages` (from the extension metadata
  or the repository index) and `Source.sourceKind`; `installSourceByName`
  (used by the web UI when restoring a backup in a browser);
  `serverIntegrationConfig` / `updateIntegrationConfig` for the new Settings →
  Integrations page (Telegram, Pushover, Gotify, MyAnimeList, AniList; the values
  are saved to config.yml and apply after a server restart).
* **Sources screen rework.** **Installed** and **Add Source** tabs; installed
  cards with `(tanoshi)` + language badges and User-installed/Bundled status;
  **Install all from Tanoshi** and **Uninstall all from Tanoshi** with language
  tag pickers (untagged sources are always installed; `(notags)` selects them
  for uninstall); built-in sources can be **Enabled/Disabled** through the
  server's `.tanoshi-disabled` marker; a bulk progress bar shows
  `Installing X / Y · name`; repositories can be added/switched from the Add
  Source tab; `Hide/Show (tanoshi)` filters the available list.
* **Keiyoushi extensions stay Android-only.** The Tachiyomi/Keiyoushi runtime is
  an Android APK/Dex bridge, so the iOS server keeps Tanoshi dylib extensions
  and reports `sourceKind: "tanoshi"` for every source.
* New deep link: `yakisiserver://sources?tab=add` opens the Add Source tab.

## What's new in 1.2.0

* **Android 0.16.20 web UI, including Performance Mode.** The embedded web UI
  is the 0.16.20 dist. **Settings → Performance Mode** now works exactly like
  the Android app: the system light/dark theme is used, custom accent palettes
  are ignored, frosted glass, blur, shadows, gradients and UI animations are
  disabled, manga cards become plain thumbnails, appearance controls are greyed
  out, and flat surfaces with reduced grid gaps speed up the library and
  catalogue.
* **System theme bridge.** The web UI now gets the real device appearance from
  `window.TanoshiApp.isSystemDark()`, the same contract the Android app
  provides, so Auto theme and Performance Mode follow the iPhone's light/dark
  setting.
* **Server parity with Android 0.16.20.** Chapter downloads work for any
  signed-in user and cache under the server data directory (`.tempchapter`),
  and `POST /api/extensions/reload` hot-reloads extensions, so installing or
  updating sources no longer restarts the server.
* **Native Performance Mode boost.** When Settings → Performance Mode is on,
  the app raises its own and the server's scheduling priority to the highest
  QoS class, gives both a +200 MB jetsam (RAM) limit via
  `memorystatus_control` (the app is signed with
  `com.apple.private.memorystatus`), and keeps the display awake so browsing
  keeps its full 60 fps. Turning it off restores the default limit and
  priority. The web UI itself already switches to plain (non-polaroid)
  thumbnails, the device light/dark theme with white/black text, no
  glass/blur/shadows and no animations.
* **Sources: update detection and Update all.** The Sources screen compares
  every installed dylib with the catalog's current iOS build (SHA-256, like the
  Android app) and shows **Installed · Update available** or
  **Installed · Latest**. A new **Update all (N)** button next to Reload
  installs every source that has an update in one tap, then restarts the server
  once and refreshes the list.

## What's new in 1.1.0

* **Source pinning works on iOS.** The embedded web UI (Android 0.16.19) stores
  pins per account through `pinnedSources` / `setPinnedSources`. The server now
  implements both fields and the new `user_pinned_source` migration, so pinned
  sources survive reloads and sync across devices signed into the same account.
* **Migrate source lists are alphabetical.** `installedSources` is returned
  sorted by source name (case-insensitive), which orders the manga-page
  **Migrate** picker and the **Settings → Migrate Manga** destination picker.
  A small `migration_sort.js` shim embedded with the web UI also sorts the
  Migrate Manga source groups (the wasm groups them by source id).
* **Server parity with Android:** Delete History (`deleteAllHistory`) and
  case-insensitive usernames (`COLLATE NOCASE`) now work on the iOS server too.
* The server build is reproducible from the patches in this repository: the
  backup/restore, layout-presets, source-pinning and alphabetical-source
  changes are checked in under `patches/`.

## Install

The app is **not** signed with an Apple certificate (that would require a Mac
and a Developer account), so it needs a jailbroken device or TrollStore:

1. Download `YakushiServer.ipa` from the [Releases](../../releases) page.
2. Open it with **TrollStore** (or any sideloading tool that can bypass code
   signing) — the app installs permanently and appears as **Yakushi Server**.
3. Launch it, wait for the server to start, and create the first account in the
   web UI. That account becomes the administrator.

From another device on the same Wi-Fi: open `http://<iphone-ip>:8080/`, or scan
the QR code on the app's server sheet.

On a rootful/rootless jailbreak with SSH, `tools/install.py` installs a locally
built bundle over USB:

```bash
python3 tools/install.py build/YakushiServer.app dev.spainclaro.yakushi.server
```

The main executable is signed with `YakushiServer.entitlements`
(`com.apple.private.memorystatus`) so Performance Mode can raise the jetsam
RAM limit; everything else is ad-hoc signed. `tools/install.py` does both.
It uploads the bundle to `/var/jb/Applications/`, `ldid`-signs every Mach-O in
it, refreshes the icon cache with `uicache` and launches the app.

## What runs inside the app

```
┌──────────────────── YakushiServer.app ────────────────────┐
│  YakushiServer (Objective-C, UIKit + WKWebView)           │
│   ├─ YKServerManager       spawns/supervises the server   │
│   ├─ YKRootViewController  full-screen web UI + pill      │
│   ├─ YKServerViewController   status, LAN URL, QR, logs   │
│   └─ YKExtensionsViewController  repository source browser│
│                                                           │
│  tanoshi  (arm64 Mach-O, the Tanoshi 0.40.0 server)       │
│   ├─ rust-embed: the Yakushi web UI (wasm)                │
│   ├─ SQLite database (bundled libsqlite3)                 │
│   ├─ libarchive (static, for CBR/CB7 archives)            │
│   └─ one worker process per extension:                    │
│        plugins/*.dylib  (arm64 source extensions)         │
└───────────────────────────────────────────────────────────┘
```

The server listens on `0.0.0.0:<port>` (default **8080**, falling back to the
next free port), so it is reachable at `http://<iphone-ip>:8080/`.

Extensions use Tanoshi's worker-process model unchanged: the server re-executes
its own binary with `--tanoshi-extension-worker --plugin <dylib>`, and each
worker `dlopen`s the signed extension. Unlike the Android build the library is
**loaded in place**, which keeps the file name intact — multi-source plugins
(`madara_multisrc`, `mangathemesia_multisrc`, …) derive the site they serve
from that name.

## Sources and repositories

The **Sources** screen (server sheet → Sources) installs extensions from
repositories:

* **Default repository** — `https://github.com/spainclaro-debug/tanoshi-extension`.
  The app looks for `ios/extensions/index.json` first (arm64 dylibs) and falls
  back to `android/extensions/index.json` / `tanoshi-extensions.json`, so the
  same repository serves both platforms.
* **Add repositories** — any GitHub link (`https://github.com/owner/repo`) or
  direct catalog `.json` URL; usual locations are probed on `main` and `master`.
* **Install pipeline** — download → size check → SHA-256 check → Mach-O check →
  ad-hoc sign with the device's `ldid` → write `<plugins>/<name>.dylib` →
  restart the server.
* **Security** — HTTPS required; plain HTTP is accepted only for loopback and
  private LAN addresses (self-hosted repositories).

Deep links:

```
yakisiserver://sources                                   open the Sources screen
yakisiserver://sources?tab=add                            open the Add Source tab
yakisiserver://sources?add=<catalog-url>                 add a repository and open it
yakisiserver://install?name=<source>&repo=<catalog-url>   install one source
yakisiserver://server                                    open the server sheet
yakisiserver://backup                                    save a backup now
yakisiserver://restore                                   open the restore file picker
yakisiserver://restore-latest                            restore the newest backup
yakisiserver://reload                                    reload the web UI
yakisiserver://update-all                                update every source that has an update
yakisiserver://performance?on=1|0                        toggle Performance Mode (same as Settings)
```

## Source pinning and migration

**Pinning.** Every row on the web UI's **Catalogue** page has a **Pin** /
**Unpin** button and pinned sources are shown in a **Pinned Sources** section.
Pins are stored per account in the server database (`user_pinned_source` table)
and served by the `pinnedSources` query and `setPinnedSources` mutation
(`[Int!]!`, accepting the large hashed extension ids), so all devices signed
into the same account see the same pins. A pinned source that is uninstalled
disappears from the section until it is installed again.

**Migrating a manga.** The **Migrate** action on a saved manga and
**Settings → Migrate Manga** both list the installed sources alphabetically by
name (case-insensitive). `installedSources` is sorted server-side; the
`migration_sort.js` shim adds the same ordering to the Migrate Manga source
groups and destination picker rendered from the prebuilt web UI.

## Backup and restore

The web UI's **Settings → Backup and Restore** page now works on iOS:

* **Save Backup** exports the library and writes
  `tanoshi-backup-YYYY-MM-DD.json` to `Documents/Yakushi/backups/`. A WKWebView
  cannot download files by itself, so the app provides the
  `window.TanoshiApp.saveBackup()` bridge the Android app also exposes; large
  backups are streamed to the app in 256 KB chunks, so size is not a limit.
* **Choose Backup File** opens the iOS document picker (Files, iCloud Drive,
  AirDrop). Android backups are the same `tanoshi-backup` v1 JSON document, so
  they restore on iOS unchanged — and iOS backups restore on Android.
* **Settings → Backup** in the native shell adds *Save backup now* and
  *Restore latest backup*, which work without the file picker (useful when the
  backup was written by this app). Restore reports imported/skipped titles,
  restored history entries and the sources the backup references.
* Restoring a backup that references sources this device does not have offers to
  install them; the app resolves them in the extension catalog, installs them,
  restarts the server and the web UI retries the restore automatically.

## Features

* Full Tanoshi 0.40.0 server + Yakushi web UI running natively on iOS.
* Library, catalogue, search, reader, downloads, history, trackers, settings.
* Nine source extensions bundled in the app, hundreds more installable from
  repositories.
* Background keep-alive: a silent audio session keeps the server and its
  extension workers alive while the app is backgrounded or the phone is locked
  (toggle in Settings).
* Server sheet with status, LAN URL + QR code, copy address, Safari, restart.
* Logs viewer tailing the server log; settings for port, keep-alive, storage
  usage, backup/restore and erasing the library.
* Backup and restore compatible with the Android app's `.json` backups, with the
  iOS document picker for importing files from Files/iCloud/AirDrop.
* Pinned catalogue sources synced per account through the server; alphabetical
  source lists when migrating a manga; working Delete History.
* Dark native shell with an adaptive status bar that follows the web UI theme.

## Building from source (Linux or Android/Termux, no Xcode)

Everything is cross-compiled on a Linux host or on Android/Termux; no Mac or
Xcode is needed. The toolchain used here:

| Piece | Where |
| --- | --- |
| clang / ld64.lld | Ubuntu `clang-18`, `lld-18`, `llvm-18` packages, extracted (no root needed) |
| iPhoneOS SDK | [theos/sdks](https://github.com/theos/sdks) → `iPhoneOS16.5.sdk` |
| Rust | 1.99.1 (matches Tanoshi's `rust-toolchain.toml`), target `aarch64-apple-ios` |
| libarchive | 3.8.11, autotools, static, built for iOS |
| ldid | on the device (`/var/jb/usr/bin/ldid`), used for signing at install time |

### 1. Toolchain and SDK

```bash
WORK="$HOME/yakushi-ios-build"       # workspace, not the repo
TC="$WORK/toolchain"
mkdir -p "$TC/debs" "$TC/llvm"
cd "$TC/debs"
apt-get download clang-18 libclang-cpp18 libllvm18 lld-18 \
                 llvm-18-linker-tools llvm-18 libclang-common-18-dev libclang1-18
for d in *.deb; do dpkg -x "$d" "$TC/llvm"; done

git clone --depth 1 --filter=blob:none --sparse https://github.com/theos/sdks.git "$TC/sdk-repo"
(cd "$TC/sdk-repo" && git sparse-checkout set iPhoneOS16.5.sdk)

curl -fsSL https://sh.rustup.rs | sh -s -- -y --no-modify-path --profile minimal
export CARGO_HOME="$TC/cargo" RUSTUP_HOME="$TC/rustup"
rustup target add aarch64-apple-ios --toolchain 1.99.1
```

The 1.1.0 IPA was actually built on Android/Termux with clang 21.1.8 and
Rust 1.99.1 built from source, using the same steps with one difference:
Termux's rustc rejects the official `rust-std-1.99.1-aarch64-apple-ios`
component (`compiler_builtins compiled by an incompatible version of rustc`,
even though the version text looks identical). Build the target std from
`rust-src-1.99.1` with the local compiler instead:

```bash
export RUSTC_BOOTSTRAP=1
CARGO_TARGET_DIR="$TC/std-build-target" cargo build --release \
    --target aarch64-apple-ios -Z build-std   # from a dummy crate
# then copy the *.rlib/*.rmeta from std-build-target/aarch64-apple-ios/release/deps
# into $(rustc --print sysroot)/lib/rustlib/aarch64-apple-ios/lib
```

Two small wrappers are needed: `toolchain/bin/ioscc` runs
`clang -target arm64-apple-ios15.0 -isysroot <SDK> -fuse-ld=lld`, and
`iosar`/`iosranlib` wrap `llvm-ar --format=darwin` / `llvm-ranlib` so C
dependencies (`libsqlite3-sys`, `ring`, …) produce Mach-O archives. `ioscc`
must exec the real clang binary itself — do **not** resolve it from
`YAKUSHI_CLANG`, because `YakushiServer/build.sh` sets `YAKUSHI_CLANG` to the
compiler wrapper it invokes (that makes the wrapper recurse). zlib must stay
enabled in libarchive: the iOS compress-tools build links `-larchive -lz`.

### 2. libarchive (static, for iOS)

```bash
cd "$TC/src/libarchive-3.8.11"
CC="../../bin/ioscc" AR=/usr/bin/ar RANLIB=/usr/bin/ranlib \
  ./configure --host=aarch64-apple-ios --disable-shared --enable-static \
    --without-xml2 --without-expat --without-openssl --without-bz2lib \
    --without-lzma --without-zstd --without-lz4 --without-iconv \
    --disable-acl --disable-xattr
make -C libarchive
mkdir -p "$TC/ios-prefix/lib" "$TC/ios-prefix/include"
cp .libs/libarchive.a "$TC/ios-prefix/lib/"
cp libarchive/archive.h libarchive/archive_entry.h "$TC/ios-prefix/include/"
"$TC/llvm/usr/lib/llvm-18/bin/llvm-ranlib" "$TC/ios-prefix/lib/libarchive.a"
```

### 3. The server

Extract the Android-patched source tree from the Yakushi repository
(`tanoshi/src` inside `tanoshi-termux-aarch64.tar.gz`), then:

```bash
cp -a Yakushi/tanoshi/src "$WORK/build/tanoshi-ios"
cp -a Yakushi/android/native/web-dist "$WORK/build/tanoshi-ios/crates/tanoshi-web/dist"
python3 "$OLDPWD/tools/prepare_web_dist.py" "$WORK/build/tanoshi-ios/crates/tanoshi-web/dist"
cp -a Yakushi/vendor/compress-tools-0.16.1 "$WORK/build/ios-vendor-compress-tools"
cd "$WORK/build/tanoshi-ios"
git apply "$OLDPWD/patches/0001-tanoshi-plugin-extension-ios.patch"
git apply "$OLDPWD/patches/0004-tanoshi-in-place-plugin-loading-ios.patch"
git apply "$OLDPWD/patches/0005-yakushi-login-register-server.patch"
git apply "$OLDPWD/patches/0006-server-delete-all-history.patch"
git apply "$OLDPWD/patches/0007-server-backup-restore.patch"
git apply "$OLDPWD/patches/0008-server-layout-presets.patch"
cp "$OLDPWD/patches/layout_presets.rs" \
   crates/tanoshi/src/presentation/rest/layout_presets.rs
git apply "$OLDPWD/patches/0009-server-case-insensitive-usernames.patch"
git apply "$OLDPWD/patches/0010-server-pinned-and-alphabetical-sources.patch"
git apply "$OLDPWD/patches/0011-server-downloads-tempchapter.patch"
cp "$OLDPWD/patches/extensions_reload.rs" \
   crates/tanoshi/src/presentation/rest/extensions.rs
git apply "$OLDPWD/patches/0012-server-extension-hot-reload.patch"
git apply "$OLDPWD/patches/0013-server-keep-in-place-plugins-on-ios.patch"
git apply "$OLDPWD/patches/0014-server-0.16.21-graphql-sources.patch"
git apply "$OLDPWD/patches/0015-server-keiyoushi-jvm-bridge.patch"
(cd ../ios-vendor-compress-tools && \
   git apply "$OLDPWD/patches/0002-compress-tools-build-ios.patch" && \
   git apply "$OLDPWD/patches/0003-compress-tools-locale-ios.patch")
printf '\n[patch.crates-io]\ncompress-tools = { path = "../ios-vendor-compress-tools" }\n' >> Cargo.toml
# .cargo/config.toml: linker = toolchain/bin/ioscc, CC/AR/RANLIB_aarch64_apple_ios,
# LIBARCHIVE_PREFIX = toolchain/ios-prefix, SDKROOT = toolchain/sdk-repo/iPhoneOS16.5.sdk
CARGO_BUILD_JOBS=6 cargo +1.99.1 build --release --target aarch64-apple-ios \
    -p tanoshi --bin tanoshi
```

`prepare_web_dist.py` copies `tools/web/migration_sort.js` into the dist and
adds a `<script>` tag for it to `index.html`; the server embeds the dist with
rust-embed at compile time. The server patches are applied in this order:
iOS plugin/loading/registration fixes (`0001`, `0004`, `0005`), server parity
patches (`0006` Delete History, `0007` backup/restore, `0008` layout presets +
`layout_presets.rs`, `0009` case-insensitive usernames), and `0010`
(per-account pinned sources + alphabetical `installedSources`).

### 4. Extensions

```bash
git clone --depth 1 https://github.com/luigi311/tanoshi-extensions "$WORK/build/extensions-src"
cd "$WORK/build/extensions-src"
git apply /path/to/Yakushi/patches/networking-helpers.patch
git apply /path/to/Yakushi/patches/extension-icons.patch
cp -a /path/to/Yakushi/extensions/* extensions/         # ported sources
cp -a /path/to/tanoshi-extension/sources/multisrc/* extensions/*_multisrc/
# patch key_from_path in the multisrc crates to also strip .dylib
cargo +1.99.1 build --release --target aarch64-apple-ios --workspace
for f in target/aarch64-apple-ios/release/lib*.dylib; do
  n=$(basename "$f" .dylib); n=${n#lib}
  cp "$f" "$WORK/build/ios-plugins-repo/$n.dylib"
done
```

### 5. The app and the IPA

```bash
YAKUSHI_WORKSPACE="$WORK" ./YakushiServer/build.sh
python3 tools/make_ipa.py build/YakushiServer.app build/YakushiServer.ipa
```

`build.sh` honours `YAKUSHI_WORKSPACE`, `YAKUSHI_TOOLCHAIN`, `YAKUSHI_SDK`,
`YAKUSHI_CLANG`, `YAKUSHI_SERVER_BIN`, `YAKUSHI_PLUGINS_DIR` and
`YAKUSHI_APP_OUT`.

## Repository layout

```
.
├── YakushiServer/
│   ├── build.sh                    builds YakushiServer.app without Xcode
│   ├── Info.plist                  iOS 15.0, URL scheme, background audio
│   ├── Assets/                     app icon set
│   ├── main.m / YKAppDelegate.[hm] app lifecycle, background keep-alive
│   ├── YKRootViewController.[hm]   WKWebView + floating server pill
│   ├── YKServerManager.[hm]        process supervision, config.yml, ports
│   ├── YKServerViewController.[hm] status sheet, LAN URL + QR code
│   ├── YKExtensionCatalog.[hm]     repositories, download, verify, sign, install
│   ├── YKExtensionsViewController.[hm]  Sources browser
│   ├── YKWebAppBridge.[hm]         window.TanoshiApp bridge (backup save)
│   ├── YKWebSession.[hm]           native backup/restore via the web UI's API
│   ├── YKSettingsViewController.[hm]    port, keep-alive, storage, reset
│   ├── YKLogViewController.[hm]    server log tail
│   ├── YKQRCode.[hm] + vendor/     Nayuki QR encoder (CoreImage crashes here)
│   ├── YKTheme.[hm]                dark "glass" theme
│   └── YKPlatformVersion.m         @available() helper for non-Xcode clang
├── patches/                        Tanoshi/compress-tools patches for iOS
│   ├── 0001-tanoshi-plugin-extension-ios.patch  PLUGIN_EXTENSION = dylib on iOS
│   ├── 0002/0003-compress-tools-*-ios.patch  libarchive + locale for iOS
│   ├── 0004-tanoshi-in-place-plugin-loading-ios.patch  keep the .dylib name
│   ├── 0005-yakushi-login-register-server.patch  self-service registration
│   ├── 0006-server-delete-all-history.patch  deleteAllHistory mutation
│   ├── 0007-server-backup-restore.patch   exportBackup/restoreBackup
│   ├── 0008-server-layout-presets.patch + layout_presets.rs  /api/layout-presets
│   ├── 0009-server-case-insensitive-usernames.patch  COLLATE NOCASE lookup
│   └── 0010-server-pinned-and-alphabetical-sources.patch  pins + sorted sources
├── tools/
│   ├── install.py                  install a .app over USB SSH (ldid + uicache)
│   ├── make_ipa.py                 wrap a .app into Payload/…ipa
│   ├── make_ios_repo.py            generate an iOS extension catalog + plugins
│   ├── prepare_web_dist.py         add migration_sort.js to a prebuilt web dist
│   ├── web/migration_sort.js       sorts the Migrate Manga source lists
│   └── dev.py                      small paramiko helper used by install.py
└── docs/                           screenshots
```

## Data and logs

| What | Where |
| --- | --- |
| Data home (`TANOSHI_HOME`) | `/var/mobile/Documents/Yakushi/` |
| Config | `…/config.yml` (generated on first run, port pinned there) |
| Database | `…/tanoshi.db` (SQLite, WAL) |
| Extensions | `…/plugins/*.dylib` |
| Local manga / downloads / cache | `…/manga`, `…/downloads`, `…/cache` |
| Server log | `…/server.log` (also tailed in the app's Logs screen) |

Because the app is installed as a jailbreak "system" app (from
`/var/jb/Applications`), `NSHomeDirectory()` is `/var/mobile`, so data lives in
`/var/mobile/Documents/Yakushi` — visible in the Files app and easy to back up.
When installed through TrollStore into a real container the same code falls back
to `<container>/Documents/Yakushi`.

## Limitations

* **Jailbreak (or TrollStore) is required.** iOS refuses to run an app that is
  not signed by Apple; this app is ad-hoc signed.
* **Not App Store material** — it spawns a child process and plays silent audio
  in the background.
* arm64 only (no arm64e or simulator slice).
* Only repositories that publish **iOS** builds can be installed from; the
  upstream catalog has Android `.so` files, the `ios/extensions/` folder in
  [tanoshi-extension](https://github.com/spainclaro-debug/tanoshi-extension)
  provides the arm64 dylibs.

## Verification performed

* Server binary executed directly on the iPhone over SSH, serving HTTP 200 and
  bootstrapping SQLite + all bundled extensions.
* App installed to `/var/jb/Applications/YakushiServer.app`, launched, web UI
  rendered in the WKWebView.
* All nine bundled extensions registered through worker processes.
* Server reachable from another machine on the LAN (`http://192.168.100.52:8080/`).
* Background keep-alive: still serving 50 s after backgrounding.
* Repository flow on the device: the default GitHub repository
  ([tanoshi-extension](https://github.com/spainclaro-debug/tanoshi-extension))
  lists all 449 sources with their iOS builds; *MangaPill* was installed over the
  internet end to end (download → SHA-256 → ldid → plugins dir → restart) and
  registered in the server log.
* Multi-source plugins: *108Read* (`mangathemesia` theme) installed from a
  catalog and resolved to `https://www.108read.com` — confirming in-place
  loading and `.dylib` name resolution.
* Backup on the device: *Save Backup* produced
  `Documents/Yakushi/backups/tanoshi-backup-2026-12-11.json` with the expected
  `tanoshi-backup` v1 document.
* Restore on the device: the document picker opens from the web UI's *Choose
  Backup File*; restoring a real backup imported its history entries. The native
  *Restore latest backup* reported “Imported 0 titles, restored 1 history
  entries” for the exported file, and a crafted backup with a missing source
  reported `missingSources: Ghost Source` on the test instance.

### 1.1.0 server and web UI fixes

* **Native server test build** (the same `crates/tanoshi`, `tanoshi-schema` and
  `migrations` tree as the iOS build, built for `aarch64-linux-android`): 34/34
  GraphQL/DB checks pass. They cover the `pinnedSources: [Int!]!` and
  `setPinnedSources(sourceIds: [Int!]!): [Int!]!` types, unauthenticated errors,
  per-user isolation, verbatim echo and duplicate dedupe, ids above 2^53
  (`9007199254740993`), ascending `pinnedSources`, migration `202612060000`
  with the same SHA-384 checksum as Android (`8ba6ee15…1670`), alphabetical
  `installedSources` (Atsumaru … WeebCentral), `deleteAllHistory`, and
  case-insensitive logins.
* **Headless-Chromium UI checks** against the patched server (10 installed
  sources + seeded library, pins starting empty): 26/26 checks pass with
  `migration_sort.js` injected — the **Migrate Manga** groups, destination
  source picker and manga-page Migrate picker are alphabetical; the
  destination/manga pickers are already alphabetical from the server sort
  (shim no-op) and the shim only reorders the wasm-side source groups; a
  pin → reload → unpin round trip goes through the server and localStorage
  (`pinnedSources` `[] → [2] → []`); no shim console errors, no loops. On the
  Android reference server without the shim the migration lists reproduce as
  unsorted (18 pass / 4 fail), while pinning already passes there — confirming
  the shim fixes exactly the group ordering the server sort cannot change.
  Focused shim tests: 42/42 (node/listener preservation, idempotent injection,
  document-start injection, no effect on catalogue/library order) and 10/10
  against an already-sorted server.
* **Secret length gotcha:** the server encrypts cover URLs with AES-128 using
  `secret.as_bytes()` as the key, so `secret` in `config.yml` must be exactly
  16 characters. The app's `generateSecret` always emits 16 characters; a
  longer hand-written secret makes the web UI fail to decode covers/library.
* **Rebuilt iOS artifacts:** `tanoshi` is a 35,615,944-byte arm64 Mach-O
  executable (SDK 16.4, deployment target 10.0, linked against
  Security/CoreFoundation/libz only), the app binary is a 393,056-byte arm64
  Mach-O (minos 15.0), and the IPA (1.1.0, build 3) is 27,252,109 bytes with
  SHA-256 `29834021833ba0e9cc74525eb9b05bbb4f080ab37d891e4248797a14afed812b`.
  The embedded web dist served by the rebuilt server contains
  `migration_sort.js` and the patched `index.html`, and the binary contains
  `user_pinned_source`, `pinnedSources`/`setPinnedSources`,
  `deleteAllHistory` and `COLLATE NOCASE`; it does not contain Android-only
  `.tempchapter` or `/api/extensions/reload`. The 9 bundled `.dylib`
  extensions were carried over unchanged from 1.0.1. This environment had no
  physical iPhone, so the 1.1.0 IPA was verified by binary/asset inspection and
  by running the identical server code natively, not by installing it on a
  device.

## Credits

* [Tanoshi](https://github.com/luigi311/tanoshi) by luigi311 — the server and web
  UI this port runs.
* [Yakushi](https://github.com/spainclaro-debug/Yakushi) — the Android app, patch
  set and build scripts this port mirrors.
* [tanoshi-extension](https://github.com/spainclaro-debug/tanoshi-extension) —
  extension sources and prebuilt binaries.
* [theos/sdks](https://github.com/theos/sdks) — iPhoneOS SDK used for the
  cross-compile.
* [Nayuki QR Code generator](https://www.nayuki.io/page/qr-code-generator-library)
  (MIT) — QR rendering in the app.

Licensed under the MIT license, see [LICENSE](LICENSE).

## Embedded JVM (Keiyoushi extensions) — work in progress

Keiyoushi publishes every extension as a JVM **JAR** (`jarUrl`, field 501 of
`index.pb`) next to the Android APK. The iOS app can host those JARs with an
embedded OpenJDK Mobile **Zero** VM plus the open-source Tachiyomi extension
host:

- `vendor/jvm/` — the JNI/JVM bridge (`TJRBridge.cpp`, `MobileNativeBridge.cpp`,
  the `jni.h` headers) from [az4521/tachiyomiazios](https://github.com/az4521/tachiyomiazios)
  (TachiyomiAZ's iOS JVM runtime), plus `YKJVMRetain.c` shims for the official
  OpenJDK snapshot.
- `YKJVM.h/.m` — starts the VM once per process and dispatches JSON to
  `app.tachiaz.runtime.ExtensionHost.dispatch`.
- `tools/fetch_jvm_runtime.py` — downloads the [openjdk-mobile/ios-tools](https://github.com/openjdk-mobile/ios-tools)
  snapshot (`OpenJDK.xcframework` + the matching Java 27 `java.base` image) and
  the TachiyomiAZ runtime resources (extension host, mobile shims, Suwayomi
  AndroidCompat JARs, Java data files from the TachiyomiAZ IPA). Nothing is
  committed; the runtime is ~85 MB.

```sh
python3 tools/fetch_jvm_runtime.py --out build/jvm-runtime
YAKUSHI_JVM_RUNTIME=build/jvm-runtime ./YakushiServer/build.sh
```

State: the VM starts inside the app on the iPhone 7 Plus (`JVM ready (ping:
pong)`, OpenJDK 27-internal Zero) and a real Keiyoushi JAR (MangaDex) loads in
the extension host and lists its sources. The loopback bridge, the Rust proxy
extension and the install/read flow in the Sources screen are still to come.

The VM derives `java.home` from the executable path + `/lib`, so the app bundle
carries a `lib -> java_bundle` symlink; the classpath must be absolute.
