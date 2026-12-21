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
JVM_RUNTIME="${YAKUSHI_JVM_RUNTIME:-$WORK_ROOT/build/jvm-runtime}"

[ -x "$CLANG" ] || { echo "clang not found at $CLANG" >&2; exit 1; }
[ -f "$SERVER_BIN" ] || { echo "server binary not found at $SERVER_BIN (run the Rust build first)" >&2; exit 1; }

echo "==> building app binary"
rm -rf "$OUT"
mkdir -p "$OUT/plugins"
JVM_OBJECTS=()
JVM_LINK=()
JVM_CFLAGS=()
if [ -d "$JVM_RUNTIME/java_bundle" ]; then
    echo "==> compiling embedded JVM bridge"
    CLANGXX="$(dirname "$CLANG")/clang++"
    [ -x "$CLANGXX" ] || CLANGXX="$CLANG"
    JVM_OBJECTS=("$OUT/tjr_bridge.o" "$OUT/mobile_bridge.o")
    JVM_CFLAGS=(-I"$HERE/vendor/jvm/include" -DYK_HAS_JVM=1)
    mkdir -p "$OUT"
    "$CLANGXX" -target arm64-apple-ios15.0 -isysroot "$SDK" -fuse-ld=lld -std=c++17 -O2 \
        -I"$HERE/vendor/jvm/include" -I"$HERE/vendor/jvm" \
        -c "$HERE/vendor/jvm/TJRBridge.cpp" -o "$OUT/tjr_bridge.o"
    "$CLANGXX" -target arm64-apple-ios15.0 -isysroot "$SDK" -fuse-ld=lld -std=c++17 -O2 \
        -I"$HERE/vendor/jvm/include" -I"$HERE/vendor/jvm" \
        -c "$HERE/vendor/jvm/MobileNativeBridge.cpp" -o "$OUT/mobile_bridge.o"
    JVM_LINK=(-framework CoreText -framework ImageIO -framework JavaScriptCore -lc++
              -Wl,-force_load,"$JVM_RUNTIME/OpenJDK.xcframework/ios-arm64/libdevice.a")
else
    echo "==> JVM runtime not found at $JVM_RUNTIME (Keiyoushi extensions disabled)" >&2
    JVM_OBJECTS=()
    JVM_CFLAGS=()
fi
"$CLANG" -target arm64-apple-ios15.0 -isysroot "$SDK" -fuse-ld=lld \
    -fobjc-arc -O2 -g -Wall -Wno-unused-parameter -Wno-deprecated-declarations \
    -framework UIKit -framework Foundation -framework WebKit -framework CoreGraphics \
    -framework CoreImage -framework AVFoundation -framework QuartzCore -lz \
    "${JVM_CFLAGS[@]}" \
    "$HERE"/main.m "$HERE"/YKAppDelegate.m "$HERE"/YKRootViewController.m \
    "$HERE"/YKServerManager.m "$HERE"/YKServerViewController.m \
    "$HERE"/YKSettingsViewController.m "$HERE"/YKLogViewController.m "$HERE"/YKExtensionsViewController.m \
    "$HERE"/YKExtensionCatalog.m "$HERE"/YKWebAppBridge.m "$HERE"/YKWebSession.m "$HERE"/YKPerformance.m \
    "$HERE"/YKTheme.m "$HERE"/YKPlatformVersion.m "$HERE"/YKQRCode.m "$HERE"/YKJVM.m "$HERE"/YKKeiyoushiBridge.m \
    "$HERE"/vendor/qrcodegen.c "$HERE"/vendor/jvm/YKJVMRetain.c "${JVM_OBJECTS[@]}" "${JVM_LINK[@]}" \
    -o "$OUT/YakushiServer"

echo "==> assembling bundle"
if [ -d "$JVM_RUNTIME/java_bundle" ]; then
    cp -R "$JVM_RUNTIME/java_bundle" "$OUT/java_bundle"
    cp -R "$JVM_RUNTIME/tachiaz-compat" "$OUT/tachiaz-compat"
    cp "$JVM_RUNTIME/tachiaz-extension-host.jar" "$OUT/tachiaz-extension-host.jar"
    cp "$JVM_RUNTIME/tachiaz-mobile-shims.jar" "$OUT/tachiaz-mobile-shims.jar"
    cp "$HERE/vendor/jvm/yakushi-unsafe-shims.jar" "$OUT/yakushi-unsafe-shims.jar"
    # The OpenJDK mobile VM derives java.home from the executable path and
    # appends "/lib", so point <bundle>/lib at the java home image.
    ln -sfn java_bundle "$OUT/lib"
    # the stubs are only needed when the runtime is absent
    rm -f "$OUT/tjr_bridge.o" "$OUT/mobile_bridge.o"
fi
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
