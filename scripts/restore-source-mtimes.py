#!/usr/bin/env python3
"""Set each tracked file's mtime to the commit that last changed it.

A fresh checkout stamps every file with 'now', which makes a restored
DerivedData look older than the sources and forces a full rebuild.
"""

import os
import subprocess
import sys


def main():
    log = subprocess.check_output(
        ["git", "log", "--pretty=format:%ct", "--name-only", "--diff-filter=ACMRT"],
        text=True,
    )
    timestamp = None
    seen = set()
    updated = 0
    for line in log.splitlines():
        if not line:
            continue
        if line.isdigit():
            timestamp = int(line)
            continue
        if timestamp is None or line in seen or not os.path.isfile(line):
            continue
        seen.add(line)
        os.utime(line, (timestamp, timestamp))
        updated += 1
    print(f"restored mtimes for {updated} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
