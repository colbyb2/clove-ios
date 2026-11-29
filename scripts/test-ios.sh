#!/bin/bash
# Keep automated tests off the simulator used for interactive Xcode runs.
# CI (when CI=true) boots that simulator while compiling, caches DerivedData
# and Swift package checkouts, and skips editor-only build work.
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
lock_dir="${TMPDIR:-/tmp}/clove-automated-tests.lock"
if ! mkdir "$lock_dir" 2>/dev/null; then
    echo "Another Clove test run is active ($lock_dir)." >&2
    exit 1
fi
simulator_id=""
boot_pid=""
build_pid=""
derived_data_path="${CLIVE_DERIVED_DATA_PATH:-${TMPDIR:-/tmp}/clove-automated-tests-derived-data}"
cleanup() {
    status=$?
    trap - EXIT
    set +e
    if [[ -n "$boot_pid" ]]; then
        kill "$boot_pid" >/dev/null 2>&1 || true
        wait "$boot_pid" >/dev/null 2>&1 || true
    fi
    if [[ -n "$build_pid" ]]; then
        pkill -P "$build_pid" >/dev/null 2>&1 || true
        kill "$build_pid" >/dev/null 2>&1 || true
        wait "$build_pid" >/dev/null 2>&1 || true
    fi
    if [[ -n "$simulator_id" ]]; then
        xcrun simctl shutdown "$simulator_id" >/dev/null 2>&1 || true
    fi
    # Test logs and the editor index are large and are not reused. The module
    # cache and SDK stat caches stay: rebuilding them dominates a warm run.
    if [[ -n "${CI:-}" ]]; then
        rm -rf \
            "$derived_data_path/Logs" \
            "$derived_data_path/Index.noindex"
    fi
    rmdir "$lock_dir" >/dev/null 2>&1 || true
    exit "$status"
}
trap cleanup EXIT

ci_phase() {
    if [[ -n "${CI:-}" ]]; then
        echo "clove-ci-phase $1 $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    fi
}

live_log="${TMPDIR:-/tmp}/clove-xcodebuild-live-$$.log"
run_filtered_xcodebuild() {
    local statuses tail
    tail="${TMPDIR:-/tmp}/clove-xcodebuild-tail-$$.txt"
    rm -f "$tail"
    : >"$live_log"
    set +e
    xcodebuild "$@" 2>&1 | python3 -u "$project_dir/scripts/filter-xcodebuild-log.py" "$tail" "$live_log"
    statuses=("${PIPESTATUS[@]}")
    set -e
    if [[ "${statuses[0]}" -ne 0 && -s "$tail" ]]; then
        echo "--- xcodebuild failed; last 80 non-empty lines ---" >&2
        cat "$tail" >&2
    fi
    rm -f "$tail"
    if [[ "${statuses[1]}" -ne 0 ]]; then
        echo "xcodebuild log filter failed (${statuses[1]})." >&2
        return "${statuses[1]}"
    fi
    return "${statuses[0]}"
}

sdk_version="$(xcrun --sdk iphonesimulator --show-sdk-version)"
runtime_id="$(xcrun simctl list runtimes --json | python3 -c '
import json, sys
sdk = sys.argv[1]
runtimes = [r for r in json.load(sys.stdin)["runtimes"]
            if r.get("isAvailable") and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS-")]
if not runtimes:
    sys.exit("No available iOS Simulator runtime. Install one in Xcode Settings.")
def version(runtime):
    return tuple(int(n) for n in runtime["version"].split("."))
matching = [r for r in runtimes if r["version"].split(".")[:2] == sdk.split(".")[:2]]
print(max(matching or runtimes, key=version)["identifier"])
' "$sdk_version")"
simulator_name="Clove Automated Tests"
simulator_id="$(xcrun simctl list devices --json | python3 -c '
import json, sys
for device in json.load(sys.stdin)["devices"].get(sys.argv[1], []):
    if device["name"] == sys.argv[2] and device.get("isAvailable"):
        print(device["udid"])
        break
' "$runtime_id" "$simulator_name")"
if [[ -z "$simulator_id" ]]; then
    simulator_id="$(xcrun simctl create "$simulator_name" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro "$runtime_id")"
fi

destination="platform=iOS Simulator,id=$simulator_id"
common=(
    -project "$project_dir/Clove.xcodeproj"
    -scheme Clove
    -derivedDataPath "$derived_data_path"
    -parallel-testing-enabled NO
    -maximum-concurrent-test-simulator-destinations 1
)

if [[ -z "${CI:-}" ]]; then
    # Wait for SpringBoard and migration to finish before asking Xcode to launch.
    xcrun simctl bootstatus "$simulator_id" -b
    xcodebuild "${common[@]}" -destination "$destination" "$@" test
    exit 0
fi

mkdir -p "$derived_data_path"
# A restored incremental graph is slower than replaying the compilation cache:
# the warm run skipped SwiftCompile and still spent about seven minutes in
# build-for-testing. Keep the cache directories and drop the products.
if [[ -d "$derived_data_path/Build" || -d "$derived_data_path/CompilationCache.noindex" ]]; then
    echo "derived-data before build:"
    du -sh "$derived_data_path"/* 2>/dev/null || true
fi
rm -rf \
    "$derived_data_path/Build" \
    "$derived_data_path/Logs" \
    "$derived_data_path/Index.noindex"
export NSUnbufferedIO=YES
ci_settings=(
    -disableAutomaticPackageResolution
    -onlyUsePackageVersionsFromResolvedFile
    -skipPackagePluginValidation
    -skipMacroValidation
    CODE_SIGNING_ALLOWED=NO
    CODE_SIGNING_REQUIRED=NO
    CODE_SIGN_IDENTITY=-
    COMPILER_INDEX_STORE_ENABLE=NO
    DEBUG_INFORMATION_FORMAT=dwarf
    ENABLE_PREVIEWS=NO
    COMPILATION_CACHE_ENABLE_CACHING=YES
    ARCHS=arm64
    ONLY_ACTIVE_ARCH=YES
    EXCLUDED_ARCHS=x86_64
)
if [[ -n "${CLIVE_SPM_CHECKOUTS_PATH:-}" ]]; then
    mkdir -p "$CLIVE_SPM_CHECKOUTS_PATH"
    ci_settings+=(-clonedSourcePackagesDirPath "$CLIVE_SPM_CHECKOUTS_PATH")
fi

# First boot of a dedicated simulator is a few minutes of data migration, and
# that migration holds CoreSimulator. xcodebuild queries the service before it
# prints anything, so start the build first and boot only after that query.
# The generic products are not tied to a simulator UDID, so a restored cache
# still runs on the dedicated device.
boot_log="${TMPDIR:-/tmp}/clove-sim-boot.log"
build_destination="generic/platform=iOS Simulator"
ci_phase "build-for-testing-start"
(
    run_filtered_xcodebuild "${common[@]}" -destination "$build_destination" "${ci_settings[@]}" "$@" -showBuildTimingSummary build-for-testing
) &
build_pid=$!

for _ in $(seq 1 90); do
    if grep -q "Command line invocation" "$live_log" 2>/dev/null; then
        break
    fi
    if ! kill -0 "$build_pid" 2>/dev/null; then
        break
    fi
    sleep 1
done

ci_phase "simulator-boot-start"
(
    xcrun simctl bootstatus "$simulator_id" -b >"$boot_log" 2>&1
    status=$?
    if [[ "$status" -eq 0 ]]; then
        echo "clove-ci-phase simulator-boot-finished $(date -u +%Y-%m-%dT%H:%M:%SZ)"
    fi
    exit "$status"
) &
boot_pid=$!

if ! wait "$build_pid"; then
    build_pid=""
    exit 1
fi
build_pid=""
ci_phase "build-for-testing-end"

ci_phase "simulator-boot-wait"
if ! wait "$boot_pid"; then
    boot_pid=""
    echo "Simulator failed to boot." >&2
    cat "$boot_log" >&2
    exit 1
fi
boot_pid=""
rm -f "$boot_log" "$live_log"
ci_phase "simulator-boot-end"

ci_phase "test-without-building-start"
run_filtered_xcodebuild "${common[@]}" -destination "$destination" "${ci_settings[@]}" "$@" test-without-building || exit $?
ci_phase "test-without-building-end"
