#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/QuotaBarTest.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
common=(Quota.swift CodexClient.swift LoginMonitor.swift Meter.swift)
xcrun swiftc -swift-version 5 "${common[@]}" Tests/MeterTests.swift -o "$tmp/unit"
"$tmp/unit"
xcrun swiftc -swift-version 5 "${common[@]}" StripView.swift MenuImage.swift Tests/LayoutTests.swift -o "$tmp/layout"
"$tmp/layout"
xcrun swiftc -swift-version 5 StripTracking.swift Tests/TrackingTests.swift -o "$tmp/tracking"
"$tmp/tracking"
if [[ "${1:-}" == "--live" ]]; then
    xcrun swiftc -swift-version 5 "${common[@]}" Tests/LiveCheck.swift -o "$tmp/live"
    "$tmp/live"
fi
