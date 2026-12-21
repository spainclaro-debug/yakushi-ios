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
            # Preserve symlinks (the app bundle's `lib -> java_bundle` link is
            # how the OpenJDK mobile VM finds java.home). os.walk does not
            # descend into symlinked directories, so record them explicitly.
            for name in list(dirs):
                full = os.path.join(root, name)
                if os.path.islink(full):
                    rel = os.path.relpath(full, os.path.dirname(app))
                    info = zipfile.ZipInfo("Payload/" + rel)
                    info.create_system = 3
                    info.external_attr = (0o120777 << 16)
                    zf.writestr(info, os.readlink(full))
                    dirs.remove(name)
            for name in files:
                full = os.path.join(root, name)
                rel = os.path.relpath(full, os.path.dirname(app))
                if os.path.islink(full):
                    info = zipfile.ZipInfo("Payload/" + rel)
                    info.create_system = 3
                    info.external_attr = (0o120777 << 16)
                    zf.writestr(info, os.readlink(full))
                    continue
                zf.write(full, os.path.join("Payload", rel))
    print(f"{out} ({os.path.getsize(out)} bytes)")


if __name__ == "__main__":
    main()
