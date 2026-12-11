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
yakisiserver://sources?add=<catalog-url>                 add a repository and open it
yakisiserver://install?name=<source>&repo=<catalog-url>   install one source
yakisiserver://server                                    open the server sheet
yakisiserver://backup                                    save a backup now
yakisiserver://restore                                   open the restore file picker
yakisiserver://restore-latest                            restore the newest backup
yakisiserver://reload                                    reload the web UI
```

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
* Dark native shell with an adaptive status bar that follows the web UI theme.

## Building from source (Linux, no Xcode)

Everything is cross-compiled on Linux. The toolchain used here:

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

Two small wrappers are needed: `toolchain/bin/ioscc` runs
`clang -target arm64-apple-ios15.0 -isysroot <SDK> -fuse-ld=lld`, and
`iosar`/`iosranlib` wrap `llvm-ar --format=darwin` / `llvm-ranlib` so C
dependencies (`libsqlite3-sys`, `ring`, …) produce Mach-O archives.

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
cp -a Yakushi/vendor/compress-tools-0.16.1 "$WORK/build/ios-vendor-compress-tools"
cd "$WORK/build/tanoshi-ios"
git apply "$OLDPWD/patches/0001-tanoshi-plugin-extension-ios.patch"
git apply "$OLDPWD/patches/0004-tanoshi-in-place-plugin-loading-ios.patch"
git apply "$OLDPWD/patches/0005-yakushi-login-register-server.patch"
(cd ../ios-vendor-compress-tools && \
   git apply "$OLDPWD/patches/0002-compress-tools-build-ios.patch" && \
   git apply "$OLDPWD/patches/0003-compress-tools-locale-ios.patch")
printf '\n[patch.crates-io]\ncompress-tools = { path = "../ios-vendor-compress-tools" }\n' >> Cargo.toml
# .cargo/config.toml: linker = toolchain/bin/ioscc, CC/AR/RANLIB_aarch64_apple_ios,
# LIBARCHIVE_PREFIX = toolchain/ios-prefix, SDKROOT = toolchain/sdk-repo/iPhoneOS16.5.sdk
CARGO_BUILD_JOBS=6 cargo +1.99.1 build --release --target aarch64-apple-ios \
    -p tanoshi --bin tanoshi
```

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
├── tools/
│   ├── install.py                  install a .app over USB SSH (ldid + uicache)
│   ├── make_ipa.py                 wrap a .app into Payload/…ipa
│   ├── make_ios_repo.py            generate an iOS extension catalog + plugins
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
