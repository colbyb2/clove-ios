#!/usr/bin/env python3
"""Stream the useful parts of an xcodebuild log.

Reads xcodebuild's combined output on stdin and prints errors, warnings,
test results, cache remarks, and the build timing summary as they arrive.
Idle gaps print the last raw line so a multi-minute stall is visible in the
job log. The process exits 0; the caller uses xcodebuild's own status.
"""

import select
import sys
import time
from collections import deque

MARKERS = (
    "error:",
    "warning:",
    "fatal error",
    "undefined symbol",
    "Undefined symbols",
    "TEST SUCCEEDED",
    "TEST FAILED",
    "Test Case ",
    "Test Suite ",
    "Failing tests:",
    "Executed ",
    "Testing started",
    "Resolved source packages",
    "Fetching from ",
    "Checking out ",
    "Creating working copy",
    "note: Building targets",
    "The following build commands failed",
    "Build description signature",
    "xcodebuild: error",
    "Cache hit",
    "Cache miss",
    "Planning",
    "Compute target dependency",
    "Create build description",
    "** ",
)


def shorten(line):
    if len(line) > 500:
        return line[:500] + " ...\n"
    return line


def main():
    tail_path = sys.argv[1] if len(sys.argv) > 1 else ""
    mirror_path = sys.argv[2] if len(sys.argv) > 2 else ""
    mirror = open(mirror_path, "w", buffering=1) if mirror_path else None
    start = time.time()
    last_report = start
    last_raw = ""
    hits = 0
    misses = 0
    in_summary = False
    tail = deque(maxlen=80)

    def stamp(now):
        return f"+{int(now - start):>4}s "

    def emit(now, line):
        nonlocal last_report
        sys.stdout.write(stamp(now) + line)
        sys.stdout.flush()
        last_report = now

    def emit_wait(now):
        shown = last_raw.strip()[:240] or "(no output yet)"
        emit(now, f"clove-xcodebuild-wait {shown}\n")

    while True:
        ready, _, _ = select.select([sys.stdin], [], [], 20)
        now = time.time()
        if not ready:
            emit_wait(now)
            continue
        line = sys.stdin.readline()
        if line == "":
            break
        if mirror is not None:
            mirror.write(line)
            mirror.flush()
        if line.strip():
            last_raw = line
            tail.append(line)
        lower = line.lower()
        if "cache hit" in lower:
            hits += 1
        if "cache miss" in lower:
            misses += 1
        if "Build Timing Summary" in line:
            in_summary = True
        if in_summary:
            if len(line) < 300:
                emit(now, shorten(line))
            continue
        if any(marker in line for marker in MARKERS):
            emit(now, shorten(line))
        elif now - last_report >= 20:
            emit_wait(now)

    emit(time.time(), f"compilation-cache hits={hits} misses={misses}\n")
    if tail_path:
        with open(tail_path, "w", errors="replace") as handle:
            handle.writelines(shorten(line) for line in tail)
    if mirror is not None:
        mirror.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
