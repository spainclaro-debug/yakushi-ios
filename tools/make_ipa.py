#!/usr/bin/env python3
"""Package a built .app into an .ipa (Payload/<App>.app) for TrollStore/Sideloadly."""
import os
import sys
import zipfile


def main():
    if len(sys.argv) < 2:
        print("usage: make_ipa.py <App.app> [out.ipa]")
        sys.exit(2)
    app = os.path.abspath(sys.argv[1].rstrip("/"))
    out = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(app), os.path.basename(app)[:-4] + ".ipa")
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
        for root, dirs, files in os.walk(app):
            for name in files:
                full = os.path.join(root, name)
                rel = os.path.relpath(full, os.path.dirname(app))
                zf.write(full, os.path.join("Payload", rel))
    print(f"{out} ({os.path.getsize(out)} bytes)")


if __name__ == "__main__":
    main()
