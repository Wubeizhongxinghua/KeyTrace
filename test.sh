#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
swiftc=(xcrun swiftc -sdk "$(xcrun --show-sdk-path)" -target "$(uname -m)-apple-macosx15.0" -swift-version 5 -warnings-as-errors)
check() {
    local name=$1
    shift
    "${swiftc[@]}" Sources/Models.swift "$@" "Tests/$name.swift" -o ".build/$name"
    ".build/$name"
}
check LanguageTests
check AppearanceTests Sources/{Theme,Appearance}.swift
check TempoTests Sources/Tempo.swift
check PedalTests Sources/Pedal.swift
check PedalSeekTests Sources/{Sound,Transport}.swift
check TempoExportTests Sources/{Sound,Transport,Media}.swift
check LedgerTests Sources/Ledger.swift
check LedgerFileTests Sources/Ledger.swift
check IOTests Sources/{MIDIHub,Sound}.swift
check RollTests Sources/Roll.swift
check TransportTests Sources/{Example,Media,Transport,Sound}.swift
for suite in SessionTests ArchiveTests MigrationTests StudioTests; do
    check "$suite" Sources/{Ledger,MIDIHub,Sound,Media,Transport,Session,Example,Bounce,Archive,Tempo,Pedal}.swift
done
check BounceTests Sources/{Sound,Bounce}.swift
check ChartTests Sources/{Theme,Roll,CalendarChart,Charts}.swift
"${swiftc[@]}" -typecheck Sources/*.swift
echo "PASS KeyTrace"
