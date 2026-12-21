#!/usr/bin/env bash
# Builds YakushiServer.app for arm64 iOS 15.0+ without Xcode.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
REPO_ROOT="$(cd "$HERE/.." && pwd -P)"

# The toolchain and the intermediate builds normally live in a separate
# workspace directory (the checkout that also contains toolchain/ and build/).
# Accept either <repo>/toolchain or a sibling workspace, or set YAKUSHI_WORKSPACE.
WORK_ROOT="${YAKUSHI_WORKSPACE:-$REPO_ROOT}"
if [ ! -d "$WORK_ROOT/toolchain" ] && [ -d "$REPO_ROOT/../toolchain" ]; then
    WORK_ROOT="$(cd "$REPO_ROOT/.." && pwd -P)"
fi

TC="${YAKUSHI_TOOLCHAIN:-$WORK_ROOT/toolchain}"
SDK="${YAKUSHI_SDK:-$TC/sdk-repo/iPhoneOS16.5.sdk}"
CLANG="${YAKUSHI_CLANG:-$TC/llvm/usr/lib/llvm-18/bin/clang}"
export LD_LIBRARY_PATH="${YAKUSHI_LLVM_LIBDIR:-$TC/llvm/usr/lib/x86_64-linux-gnu}"
OUT="${YAKUSHI_APP_OUT:-$WORK_ROOT/build/YakushiServer.app}"
SERVER_BIN="${YAKUSHI_SERVER_BIN:-$WORK_ROOT/build/tanoshi-ios/target/aarch64-apple-ios/release/tanoshi}"
PLUGINS_DIR="${YAKUSHI_PLUGINS_DIR:-$WORK_ROOT/build/ios-plugins}"

[ -x "$CLANG" ] || { echo "clang not found at $CLANG" >&2; exit 1; }
[ -f "$SERVER_BIN" ] || { echo "server binary not found at $SERVER_BIN (run the Rust build first)" >&2; exit 1; }

echo "==> building app binary"
rm -rf "$OUT"
mkdir -p "$OUT/plugins"
"$CLANG" -target arm64-apple-ios15.0 -isysroot "$SDK" -fuse-ld=lld \
    -fobjc-arc -O2 -g -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    -framework UIKit -framework Foundation -framework WebKit -framework CoreGraphics \
    -framework CoreImage -framework AVFoundation -framework QuartzCore -lz \
    "$HERE"/main.m "$HERE"/YKAppDelegate.m "$HERE"/YKRootViewController.m \
    "$HERE"/YKServerManager.m "$HERE"/YKServerViewController.m \
    "$HERE"/YKSettingsViewController.m "$HERE"/YKLogViewController.m "$HERE"/YKExtensionsViewController.m \
    "$HERE"/YKExtensionCatalog.m "$HERE"/YKWebAppBridge.m "$HERE"/YKWebSession.m "$HERE"/YKPerformance.m \
    "$HERE"/YKTheme.m "$HERE"/YKPlatformVersion.m "$HERE"/YKQRCode.m \
    "$HERE"/vendor/qrcodegen.c \
    -o "$OUT/YakushiServer"

echo "==> assembling bundle"
cp "$HERE/Info.plist" "$OUT/Info.plist"
cp "$HERE/YakushiServer.entitlements" "$OUT/YakushiServer.entitlements"
cp "$HERE"/Assets/*.png "$OUT/"
printf 'APPL????' > "$OUT/PkgInfo"
cp "$SERVER_BIN" "$OUT/tanoshi"
chmod 755 "$OUT/YakushiServer" "$OUT/tanoshi"
if compgen -G "$PLUGINS_DIR/*.dylib" > /dev/null; then
    cp "$PLUGINS_DIR"/*.dylib "$OUT/plugins/"
    chmod 755 "$OUT"/plugins/*.dylib
fi

echo "==> built $OUT"
ls -la "$OUT"
