#!/usr/bin/env python3
"""Install a built .app bundle onto the jailbroken iPhone and launch it.

Usage: python tools/install.py <path/to/App.app> <bundle-id>
"""
import os
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from dev import connect, run, put_tree  # noqa: E402

APPS_DIR = "/var/jb/Applications"


def sign_bundle(client, app_name):
    app = f"{APPS_DIR}/{app_name}"
    cmd = (
        f"cd {app} && "
        f"find . -type f \\( -name '*.dylib' -o -name '*.so' \\) -exec /var/jb/usr/bin/ldid -S {{}} \\; 2>&1; "
        f"find . -maxdepth 1 -type f -perm -u+x ! -name '*.dylib' ! -name '{app_name}' -exec /var/jb/usr/bin/ldid -S {{}} \\; 2>&1; "
        # The main executable carries com.apple.private.memorystatus for the
        # Performance Mode RAM boost (memorystatus_control).
        f"if [ -f {app_name}.entitlements ]; then "
        f"/var/jb/usr/bin/ldid -S{app_name}.entitlements {app_name} 2>&1; "
        f"else /var/jb/usr/bin/ldid -S {app_name} 2>&1; fi; "
        f"chown -R root:wheel {app} && chmod -R a+rX {app} && "
        f"chmod 755 {app}/* 2>/dev/null; "
        f"uicache -p {app} 2>&1"
    )
    rc, out, err = run(client, cmd, timeout=180)
    return rc, out, err


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    app_path = os.path.abspath(sys.argv[1])
    bundle_id = sys.argv[2]
    app_name = os.path.basename(app_path)

    client = connect()
    rc, out, _ = run(client, f"killall -q {bundle_id.split('.')[-1]} 2>/dev/null; true")
    print("==> uploading", app_name)
    for attempt in range(3):
        rc, out, err = put_tree(client, app_path, APPS_DIR)
        if rc == 0:
            break
        print("upload attempt failed:", rc, err[:300])
        time.sleep(1)
    print("==> signing")
    rc, out, err = sign_bundle(client, app_name)
    print(out.strip()[:800], err.strip()[:400])
    print("==> launching", bundle_id)
    rc, out, err = run(client, f"/var/jb/usr/bin/uiopen --bundleid {bundle_id} 2>&1", timeout=40)
    print("launch:", rc, out.strip()[:300], err.strip()[:200])
    client.close()


if __name__ == "__main__":
    main()
