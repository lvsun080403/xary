#!/usr/bin/env python3
"""Pack a release tree into a portable zip.

Windows' Compress-Archive writes backslash separators and drops Unix permission bits, which
breaks `unzip` on macOS (the .app binary arrives non-executable and the bundle looks corrupt).
This writes forward-slash names and restores mode 0755 for things that must be executable.

    python tools/pack_release.py <src-dir> <out.zip>
"""
import os
import stat
import sys
import zipfile

EXEC_SUFFIX = (".sh",)
EXEC_NAME = {"xray", "xray.exe", "Xary"}
EXEC_PART = {"MacOS"}


def mode_for(rel, name):
    parts = set(rel.split("/"))
    if name in EXEC_NAME or name.endswith(EXEC_SUFFIX) or parts & EXEC_PART:
        return stat.S_IFREG | 0o755
    return stat.S_IFREG | 0o644


def pack(src, out):
    src = os.path.abspath(src)
    count = 0
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for dirpath, dirnames, filenames in os.walk(src):
            dirnames.sort()
            for name in sorted(filenames):
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, src).replace(os.sep, "/")
                info = zipfile.ZipInfo(rel, date_time=(2026, 12, 8, 0, 0, 0))
                info.create_system = 3  # unix
                info.external_attr = mode_for(rel, name) << 16
                info.compress_type = zipfile.ZIP_DEFLATED
                with open(full, "rb") as fh:
                    zf.writestr(info, fh.read(), compresslevel=9)
                count += 1
    return count


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    n = pack(sys.argv[1], sys.argv[2])
    print("%s: %d files, %.2f MB" % (sys.argv[2], n, os.path.getsize(sys.argv[2]) / 1048576))
