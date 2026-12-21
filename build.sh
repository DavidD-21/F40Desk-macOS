#!/bin/bash
set -eu
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/f40-swift-modules"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
swiftc -swift-version 5 Core.swift Connection.swift Metrics.swift Relay.swift Power.swift ManagementLogin.swift Test/main.swift -o "$tmp/checks"
"$tmp/checks"
dest="$tmp/F40Desk.app/Contents"
mkdir -p "$dest/MacOS" "$dest/Resources"
swiftc Tools/Icon.swift -o "$tmp/icon"
"$tmp/icon" "$dest/Resources/AppIcon.icns"
swiftc -swift-version 5 -parse-as-library Core.swift Connection.swift Metrics.swift NetworkKit.swift ManagementLogin.swift Login.swift ManagementPassword.swift LoginPanel.swift Dashboard.swift Desk.swift Hotspot.swift Design.swift Relay.swift MessagesBridge.swift RelayPanel.swift Power.swift PowerPanel.swift UI.swift -o "$dest/MacOS/F40Desk"
cp Info.plist "$dest/"
codesign --force -s - --identifier local.f40desk.client "$tmp/F40Desk.app"
codesign --verify --strict "$tmp/F40Desk.app"
ditto "$tmp/F40Desk.app" "${F40_OUTPUT:-F40Desk.app}"
codesign --verify --strict "${F40_OUTPUT:-F40Desk.app}"
