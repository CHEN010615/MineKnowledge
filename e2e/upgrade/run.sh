#!/bin/bash
set -euo pipefail
umask 077

if [[ $# -ne 3 ]]; then
    printf 'Usage: bash %s <iOS git repo> <dedicated booted simulator UDID> <scratch directory>\n' "$0" >&2
    printf '       bash %s --build-only <iOS git repo> <scratch directory>\n' "$0" >&2
    exit 2
fi

here=$(cd "$(dirname "$0")" && pwd -P)
mkdir -p "$3"
work=$(mktemp -d "$(cd "$3" && pwd -P)/mk-fake-upgrade.XXXXXXXX")
printf 'M3_UPGRADE_EVIDENCE %s\n' "$work"
if [[ $1 == --build-only ]]; then
    repo=$2
    destination='generic/platform=iOS Simulator'
else
    repo=$1
    udid=$2
    xcrun simctl list devices booted --json | python3 "$here/harness.py" booted "$udid"
    destination="platform=iOS Simulator,id=$udid"
fi

old=c6dd18e9b0ca4db8286d0955a1a08ec12f8a5092
new=4cecd1423e8bb536526a85fe08281a4c8eae58ec
git -C "$repo" cat-file -e "$old^{commit}"
git -C "$repo" cat-file -e "$new^{commit}"
mkdir "$work/state"
target=MineKnowledgeFoundationTests
export COPYFILE_DISABLE=1

build() {
    local phase=$1 commit=$2 version=$3 source=$4
    local snapshot="$work/$phase/source"
    mkdir -p "$snapshot"
    git -C "$repo" archive "$commit" | tar -xf - -C "$snapshot"
    python3 "$here/harness.py" prepare "$snapshot" "$version"
    # This tracked source slot belongs to the non-hosted unit test target in both pins.
    cp "$here/$source" "$snapshot/Tests/CoreDirectoriesTests.swift"
    xcodebuild -project "$snapshot/MineKnowledge.xcodeproj" \
        -scheme M3Upgrade -destination "$destination" \
        -derivedDataPath "$work/$phase/DerivedData" \
        -clonedSourcePackagesDirPath "$work/$phase/SourcePackages" \
        -onlyUsePackageVersionsFromResolvedFile -jobs 2 -parallel-testing-enabled NO \
        CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
        DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER= \
        build-for-testing >"$work/$phase-build.log" 2>&1 || {
        local rc=$?
        printf 'M3_UPGRADE_BUILD_FAILED %s exit %d\n' "$phase" "$rc" >&2
        return "$rc"
    }
    python3 "$here/harness.py" configure "$work/$phase/DerivedData/Build/Products" "$work/state"
    printf 'M3_UPGRADE_BUILD_OK %s\n' "$phase"
}

build old "$old" 0.2.0-rc.2 SeedTests.swift
build new "$new" 0.3.0 VerifyTests.swift
if [[ $1 == --build-only ]]; then
    exit 0
fi

test_phase() {
    local phase=$1 method=$2
    local result="$work/${method##*/}.xcresult"
    xcodebuild test-without-building \
        -xctestrun "$work/$phase/DerivedData/Build/Products/M3Upgrade.xctestrun" \
        -destination "$destination" -parallel-testing-enabled NO \
        "-only-testing:$target/$method" -resultBundlePath "$result" \
        >"$work/${method##*/}.log" 2>&1 || {
        local rc=$?
        printf 'M3_UPGRADE_TEST_FAILED %s exit %d\n' "$method" "$rc" >&2
        return "$rc"
    }
    xcrun xcresulttool get test-results summary --path "$result" \
        | python3 "$here/harness.py" passed "$method"
    printf 'M3_UPGRADE_PHASE_OK %s\n' "$method"
}

test_phase old M3UpgradeSeedTests/testSeedLegacyFake
test_phase new M3UpgradeVerifyTests/testFailedImportRetainsExport
test_phase new M3UpgradeVerifyTests/testRecoverUpgrade
test_phase new M3UpgradeVerifyTests/testReopenDoesNotReimport
test_phase new M3UpgradeVerifyTests/testFreshInstall
printf 'M3_FAKE_UPGRADE_OK\n'
