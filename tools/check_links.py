#!/usr/bin/env python3
"""Fail if a Markdown file links to a relative path that does not exist.

Anchors (#roadmap) and absolute URLs are skipped: the first is checked by GitHub's renderer,
the second is not ours to verify.
"""
import os
import re
import sys

LINK = re.compile(r"!?\[[^\]]*\]\((?P<target>[^)\s]+)(?:\s+\"[^\"]*\")?\)")
SKIP_DIRS = {".git", "node_modules", "__pycache__", "build", "dist", "app", "v2rayN"}


def markdown_files(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for name in filenames:
            if name.lower().endswith((".md", ".markdown")):
                yield os.path.join(dirpath, name)


def check(root):
    bad = []
    for path in markdown_files(root):
        rel_dir = os.path.dirname(path)
        with open(path, encoding="utf-8", errors="replace") as fh:
            for lineno, line in enumerate(fh, 1):
                for m in LINK.finditer(line):
                    target = m.group("target")
                    if target.startswith(("#", "http://", "https://", "mailto:", "<")):
                        continue
                    target = target.split("#", 1)[0].split("?", 1)[0]
                    if not target:
                        continue
                    resolved = os.path.normpath(os.path.join(rel_dir, target))
                    if not os.path.exists(resolved):
                        bad.append("%s:%d  %s" % (os.path.relpath(path, root), lineno, target))
    return bad


if __name__ == "__main__":
    root = sys.argv[1] if len(sys.argv) > 1 else "."
    problems = check(root)
    if problems:
        print("broken relative links:")
        for p in problems:
            print("  " + p)
        sys.exit(1)
    print("all relative links resolve")
