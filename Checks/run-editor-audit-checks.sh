#!/bin/zsh
set -eu
cd "${0:A:h:h}"
check_dir=$(mktemp -d /tmp/TeleHero-editor-audit.XXXXXX)
trap 'rm -rf "$check_dir"' EXIT
cp TeleHero/{EditProject,SequenceEngine,PhotoClipEngine,SequenceSession,TakeStore}.swift Checks/EditorAuditChecks.swift "$check_dir/"
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
xcrun swiftc -target "$(uname -m)-apple-macos15.0" "$check_dir/"*.swift -o "$check_dir/checks"
"$check_dir/checks" "$@"
