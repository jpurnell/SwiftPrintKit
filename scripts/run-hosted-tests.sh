#!/bin/sh
# Runs the renderer's tests hosted in an app on the iOS and visionOS simulators.
#
# Unhosted `swift test` on an iOS simulator hangs, so these tests run through an xcodegen-generated host app and test bundle
# (Host/project.yml). macOS needs none of this: `swift test` runs the same tests there.
#
#   scripts/run-hosted-tests.sh [iphone|ipad|vision|all]      (default: all)
#
# Each run has a hard time limit (default 900 s, HOSTED_TIMEOUT to change it). One xcodebuild once stalled for about eight minutes
# with no output, so a run that goes quiet is killed and reported, never waited on silently.
set -eu

root="$(cd "$(dirname "$0")/.." && pwd)"
target="${1:-all}"
limit="${HOSTED_TIMEOUT:-900}"
export DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"

command -v xcodegen >/dev/null 2>&1 || { echo "xcodegen is not installed (brew install xcodegen)" >&2; exit 1; }

# Everything generated lives in a temporary directory, never in the repository: a committed `@main App`, or a .xcodeproj on disk
# (git-ignored or not), makes the quality gate treat this package as an app (privacy-manifest error, menu-commands warning).
work="${TMPDIR:-/tmp}/swiftprintkit-host"
mkdir -p "$work/App"
# An empty host application. The renderer's tests are loaded into it so they run inside a real app process: unhosted `swift test`
# on an iOS simulator hangs, and ImageRenderer wants an app.
cat > "$work/App/App.swift" <<'SWIFT'
import SwiftUI

@main
struct HostApp: App {
    var body: some Scene {
        WindowGroup { Text("SwiftPrintKit test host") }
    }
}
SWIFT
sed -e "s|__ROOT__|$root|g" -e "s|__APP__|$work/App|g" "$root/Host/project.yml" > "$work/project.yml"
(cd "$work" && xcodegen generate --quiet --spec project.yml)

run() {
    name="$1"
    destination="$2"
    log="${TMPDIR:-/tmp}/swiftprintkit-hosted-$name.log"
    echo "== $name: $destination"
    xcodebuild test -project "$work/SwiftPrintKitHost.xcodeproj" -scheme HostApp -destination "$destination" \
        -derivedDataPath "${TMPDIR:-/tmp}/swiftprintkit-hosted-dd" >"$log" 2>&1 &
    pid=$!
    waited=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$waited" -ge "$limit" ]; then
            echo "$name: no result after ${limit}s; killing xcodebuild (log: $log)" >&2
            kill "$pid" 2>/dev/null || true
            return 2
        fi
        sleep 5
        waited=$((waited + 5))
    done
    status=0
    wait "$pid" || status=$?
    grep -E "Test run with|TEST (SUCCEEDED|FAILED)|error:" "$log" | tail -5
    echo "$name: exit $status (log: $log)"
    return "$status"
}

result=0
case "$target" in
    iphone|all) run iphone "platform=iOS Simulator,name=iPhone 18 Pro" || result=1 ;;
esac
case "$target" in
    ipad|all) run ipad "platform=iOS Simulator,name=iPad Pro 11-inch (M5)" || result=1 ;;
esac
case "$target" in
    vision|all) run vision "platform=visionOS Simulator,name=Apple Vision Pro" || result=1 ;;
esac
exit "$result"
