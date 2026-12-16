#!/usr/bin/env python3
"""Add the iOS web-UI shims to a prebuilt Yakushi web dist.

The embedded web UI is the Android 0.16.19 dist (the wasm source for that
exact build is not published). Its "Migrate Manga" page groups the library by
source id and lists destination sources in server order, so the source groups
are not alphabetical even when the server sorts `installedSources`.

This script copies `tools/web/migration_sort.js` into the dist and adds a
`<script>` tag for it to `index.html`. The shim sorts those lists at runtime;
the rest of the dist is untouched. Run it after copying `web-dist` from the
Yakushi repository and before building the server (the dist is embedded with
rust-embed at compile time).

Usage:
    python3 tools/prepare_web_dist.py <path/to/crates/tanoshi-web/dist> \
        [path/to/migration_sort.js]
"""

import os
import shutil
import sys

TAG = '<script src="/migration_sort.js" defer></script>'


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    dist = os.path.abspath(argv[1])
    script = os.path.abspath(
        argv[2]
        if len(argv) > 2
        else os.path.join(os.path.dirname(os.path.abspath(__file__)), "web", "migration_sort.js")
    )
    index = os.path.join(dist, "index.html")
    if not os.path.isfile(index):
        print(f"error: {index} is missing; pass the web-dist directory", file=sys.stderr)
        return 1
    if not os.path.isfile(script):
        print(f"error: shim not found at {script}", file=sys.stderr)
        return 1

    shutil.copyfile(script, os.path.join(dist, "migration_sort.js"))
    with open(index, "r", encoding="utf-8") as handle:
        html = handle.read()
    if TAG not in html:
        if "</body>" not in html:
            print(f"error: {index} has no </body> tag", file=sys.stderr)
            return 1
        html = html.replace("</body>", f"    {TAG}\n</body>", 1)
        with open(index, "w", encoding="utf-8") as handle:
            handle.write(html)
        print(f"injected {TAG} into {index}")
    else:
        print(f"{index} already loads migration_sort.js")
    print(f"copied {script} -> {os.path.join(dist, 'migration_sort.js')}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
