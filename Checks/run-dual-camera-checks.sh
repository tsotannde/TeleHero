#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
check_dir=$(mktemp -d /tmp/TeleHero-dual-check.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
cp TeleHero/DualCameraLayout.swift Checks/DualCameraChecks.swift "$check_dir/"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcrun swiftc -target "$(uname -m)-apple-macos15.0" "$check_dir/"*.swift -o "$check_dir/checks"
"$check_dir/checks"
