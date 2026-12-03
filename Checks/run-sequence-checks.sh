#!/bin/zsh
set -eu
cd "${0:A:h:h}"
check_dir=$(mktemp -d /tmp/TeleHero-sequence-checks.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
cp TeleHero/EditProject.swift TeleHero/SequenceEngine.swift Checks/SequenceEditingChecks.swift "$check_dir/"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcrun swiftc -target "$(uname -m)-apple-macos15.0" "$check_dir/EditProject.swift" "$check_dir/SequenceEngine.swift" "$check_dir/SequenceEditingChecks.swift" -o "$check_dir/checks"
"$check_dir/checks" "$@"
