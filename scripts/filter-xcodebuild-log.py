#!/usr/bin/env python3
"""Print errors, warnings, test results, and the build timing summary from an xcodebuild log.

Usage: filter-xcodebuild-log.py LOGFILE EXIT_STATUS
Exits with EXIT_STATUS so a failing xcodebuild still fails the job.
"""

import sys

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
    "** ",
)


def shorten(line):
    if len(line) > 500:
        return line[:500] + " ...\n"
    return line


def main():
    path = sys.argv[1]
    status = int(sys.argv[2])
    with open(path, errors="replace") as handle:
        lines = handle.readlines()

    hits = sum(1 for line in lines if "cache hit" in line.lower())
    misses = sum(1 for line in lines if "cache miss" in line.lower())
    in_summary = False
    for line in lines:
        if "Build Timing Summary" in line:
            in_summary = True
        if in_summary:
            if len(line) < 300:
                sys.stdout.write(line)
            continue
        if any(marker in line for marker in MARKERS):
            sys.stdout.write(shorten(line))

    print(f"compilation-cache hits={hits} misses={misses}")
    if status != 0:
        print("--- xcodebuild failed; last 80 non-empty lines ---")
        tail = [line for line in lines if line.strip()][-80:]
        for line in tail:
            sys.stdout.write(shorten(line))
    return status


if __name__ == "__main__":
    sys.exit(main())
