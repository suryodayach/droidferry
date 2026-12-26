#!/bin/bash
# Usage: scripts/test.sh [serial ...]
# Unit tests always run. Device tests run on the given devices, in parallel.
set -uo pipefail
cd "$(dirname "$0")/.."
swift build --build-tests 2>&1 | grep -E 'error|warning: [^u'"'"']' | cut -c1-300
[ "${PIPESTATUS[0]}" = 0 ] || { echo "build failed"; exit 1; }
bin=$(swift build --show-bin-path)
logs=$(mktemp -d); trap 'rm -rf "$logs"' EXIT
D=FerryCoreTests.DeviceTests
big=$D/testProgressAndCancelLeaveNothingBehind
small=$D/testLineBreakInNameIsLeftOut,$D/testAwkwardNamesRoundTrip,$D/testFolderRoundTrip,$D/testReplaceAndConflict,$D/testRenameAndDelete,$D/testListingMissingFolderFails,$D/testEmptyFolderAndRecentFiles,$D/testPrivateStorage
thumbs=$D/testThumbnails
pids=()
run() { DROIDFERRY_TEST_SERIAL=$2 xcrun xctest -XCTest "$3" "$bin/${3%%.*}.xctest" >"$logs/$1" 2>&1 & pids+=($!); }
run unit "" FerryCoreTests.ParseTests,FerryCoreTests.ArrangementTests,FerryCoreTests.PlatformToolsTests,FerryCoreTests.USBPhoneTests
run plan "" DroidferryTests.UploadPlanTests,DroidferryTests.UnlistedPhoneTests,DroidferryTests.QuitPromptTests
if [ $# -gt 0 ]; then run small "$1" "$small"; run big "${2:-$1}" "$big"; run thumbs "$1" "$thumbs"; A=DroidferryTests.AppModelTests; run app "${2:-$1}" $A/testUploadBrowseDragOutAndShutDown; run views "$1" $A/testViewsSortGroupAndLoadThumbnails,$A/testRemovesPartialsLeftByAnUnpluggedPhone,$A/testRetryAfterFailure; run large "$1" $A/testLargeFolder; fi
status=0; for p in "${pids[@]}"; do wait "$p" || status=1; done
cat "$logs"/* | grep -E "error:|Test Case.*(passed|failed|skipped)|skipped:|LARGE FOLDER"
[ $status = 0 ] && echo "ALL PASSED" || echo "FAILED"
exit $status
