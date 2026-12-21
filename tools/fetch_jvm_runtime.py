#!/usr/bin/env python3
"""Download the prebuilt OpenJDK Mobile iOS runtime and the TachiyomiAZ JVM
resources (extension host, mobile shims, Suwayomi AndroidCompat jars).

Nothing here is committed to the repo: the runtime is ~100 MB of third-party
binaries. Use:

    python3 tools/fetch_jvm_runtime.py --out build/jvm-runtime

The TachiyomiAZ nightly IPA already contains the assembled java_bundle plus the
JARs; OpenJDK.xcframework comes from the official openjdk-mobile/ios-tools
snapshot release.
"""
import argparse
import os
import shutil
import urllib.request
import zipfile
import pathlib

OPENJDK_URL = "https://github.com/openjdk-mobile/ios-tools/releases/download/snapshot/OpenJDK.xcframework.zip"
JAVA_BUNDLE_URL = "https://github.com/openjdk-mobile/ios-tools/releases/download/snapshot/java_bundle-device.zip"
TAZ_RELEASE_API = "https://api.github.com/repos/az4521/TachiyomiAZ/releases/tags/ios-nightly"
TAZ_FALLBACK_IPA = "https://github.com/az4521/TachiyomiAZ/releases/download/ios-nightly/TachiyomiAZ-iOS-820a5cf.ipa"


def download(url, path, token=None):
    request = urllib.request.Request(url, headers={"User-Agent": "yakushi-ios"})
    if token:
        request.add_header("Authorization", "Bearer " + token)
    with urllib.request.urlopen(request, timeout=600) as response, open(path, "wb") as handle:
        shutil.copyfileobj(response, handle)
    return path


def latest_ipa_url(token=None):
    try:
        import json
        request = urllib.request.Request(TAZ_RELEASE_API, headers={"User-Agent": "yakushi-ios"})
        if token:
            request.add_header("Authorization", "Bearer " + token)
        with urllib.request.urlopen(request, timeout=60) as response:
            release = json.load(response)
        assets = sorted(release.get("assets", []), key=lambda a: a.get("created_at", ""))
        if assets:
            return assets[-1]["browser_download_url"]
    except Exception as error:  # noqa: BLE001 - fall back to the pinned nightly
        print("release lookup failed (%s); using pinned IPA" % error)
    return TAZ_FALLBACK_IPA


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="build/jvm-runtime")
    parser.add_argument("--cache", default="build/jvm-cache")
    args = parser.parse_args()
    token = os.environ.get("GITHUB_TOKEN")
    out = os.path.abspath(args.out)
    cache = os.path.abspath(args.cache)
    os.makedirs(out, exist_ok=True)
    os.makedirs(cache, exist_ok=True)

    xcf = os.path.join(out, "OpenJDK.xcframework")
    if not os.path.isdir(xcf):
        archive = os.path.join(cache, "OpenJDK.xcframework.zip")
        if not os.path.exists(archive):
            print("downloading OpenJDK.xcframework")
            download(OPENJDK_URL, archive, token)
        with zipfile.ZipFile(archive) as z:
            z.extractall(out)
        print("OpenJDK.xcframework:", xcf)

    if not os.path.isdir(os.path.join(out, "java_bundle")):
        ipa = os.path.join(cache, "TachiyomiAZ-ios.ipa")
        if not os.path.exists(ipa):
            url = latest_ipa_url(token)
            print("downloading", url)
            download(url, ipa, token)
        tmp = os.path.join(cache, "ipa-extract")
        shutil.rmtree(tmp, ignore_errors=True)
        with zipfile.ZipFile(ipa) as z:
            members = [m for m in z.namelist() if m.startswith("Payload/TachiyomiAZ.app/")]
            z.extractall(tmp, members=members)
        app = os.path.join(tmp, "Payload", "TachiyomiAZ.app")
        for name in ("java_bundle", "tachiaz-compat"):
            target = os.path.join(out, name)
            if os.path.isdir(target):
                shutil.rmtree(target)
            shutil.copytree(os.path.join(app, name), target)
        for name in ("tachiaz-extension-host.jar", "tachiaz-mobile-shims.jar"):
            shutil.copy2(os.path.join(app, name), os.path.join(out, name))
        # The TachiyomiAZ image is Java 26, but the official openjdk-mobile/ios-tools
        # VM is Java 27. Graft the VM's matching java.base image (lib/modules +
        # release) onto TachiyomiAZ's data files (conf, lib/security, tzdb).
        snapshot_bundle = os.path.join(out, "java_bundle-snapshot")
        if not os.path.isdir(snapshot_bundle):
            archive = os.path.join(cache, "java_bundle-device.zip")
            if not os.path.exists(archive):
                print("downloading java_bundle-device")
                download(JAVA_BUNDLE_URL, archive, token)
            with zipfile.ZipFile(archive) as z:
                z.extractall(out)
            extracted = os.path.join(out, "java_bundle-device")
            if os.path.isdir(extracted):
                snapshot_bundle = extracted
        modules = os.path.join(snapshot_bundle, "lib", "modules")
        if os.path.exists(modules):
            shutil.copy2(modules, os.path.join(out, "java_bundle", "lib", "modules"))
            release = os.path.join(snapshot_bundle, "release")
            if os.path.exists(release):
                shutil.copy2(release, os.path.join(out, "java_bundle", "release"))
            print("grafted Java 27 java.base image onto the TachiyomiAZ data files")
        shutil.rmtree(tmp, ignore_errors=True)
        print("TachiyomiAZ runtime jars extracted to", out)

    # Always make sure the java.base image matches the OpenJDK Mobile VM.
    snapshot_bundle = os.path.join(out, "java_bundle-device")
    if not os.path.isdir(snapshot_bundle):
        archive = os.path.join(cache, "java_bundle-device.zip")
        if not os.path.exists(archive):
            print("downloading java_bundle-device")
            download(JAVA_BUNDLE_URL, archive, token)
        with zipfile.ZipFile(archive) as z:
            z.extractall(out)
    modules = os.path.join(snapshot_bundle, "lib", "modules")
    release = os.path.join(snapshot_bundle, "release")
    target_modules = os.path.join(out, "java_bundle", "lib", "modules")
    if os.path.exists(modules) and os.path.exists(target_modules):
        current = pathlib.Path(target_modules).read_bytes()[:16]
        wanted = pathlib.Path(modules).read_bytes()[:16]
        if current != wanted:
            shutil.copy2(modules, target_modules)
            if os.path.exists(release):
                shutil.copy2(release, os.path.join(out, "java_bundle", "release"))
            print("grafted the matching OpenJDK Mobile java.base image")
    else:
        print("warning: java_bundle-device image not available; using TachiyomiAZ image")

    def size(path):
        total = 0
        for root, _, files in os.walk(path):
            for name in files:
                full = os.path.join(root, name)
                if not os.path.islink(full):
                    total += os.path.getsize(full)
        return total

    print("java_bundle: %.1f MB" % (size(os.path.join(out, "java_bundle")) / 1048576))
    print("tachiaz-compat: %.1f MB" % (size(os.path.join(out, "tachiaz-compat")) / 1048576))
    print("OpenJDK.xcframework: %.1f MB" % (size(xcf) / 1048576))
    print("runtime ready at", out)


if __name__ == "__main__":
    main()
