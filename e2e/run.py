"""Run on a newly created simulator. All Xcode edits live in disposable git archives."""

import argparse
import json
import os
import plistlib
import shutil
import subprocess
import uuid
from pathlib import Path
from urllib.request import urlopen

from acceptance import APP, CORE, VERSION, check_requests, verified_versions
from prepare_ui import attach_tests
from vendor import fixture

HERE = Path(__file__).resolve().parent
SIM = ["xcrun", "simctl"]
DRIVER = "com.mineknowledge.m3"


def capture(*args):
    return subprocess.check_output(args, text=True).strip()


def build(ios, work, udid, mode):
    source = work / mode
    source.mkdir()
    subprocess.run(
        ["git", "-C", ios, "archive", APP, "-o", work / "app.tar"], check=True
    )
    subprocess.run(["tar", "-xf", work / "app.tar", "-C", source], check=True)
    derived = source / "DerivedData"
    settings = [
        "xcodebuild",
        "-project",
        "MineKnowledge.xcodeproj",
        "-scheme",
        "MineKnowledge",
        "-destination",
        f"platform=iOS Simulator,id={udid}",
        "-derivedDataPath",
        derived,
        "-onlyUsePackageVersionsFromResolvedFile",
        "-packageAuthorizationProvider",
        "netrc",
        "-parallel-testing-enabled",
        "NO",
        "-jobs",
        "3",
        "CODE_SIGNING_ALLOWED=YES",
        "CODE_SIGN_IDENTITY=-",
        "CODE_SIGN_STYLE=Manual",
        "DEVELOPMENT_TEAM=",
        "PROVISIONING_PROFILE_SPECIFIER=",
    ]
    if mode == "ui":
        for script in ("check-page-boundary.py", "check-core-products.py"):
            subprocess.run([source / "scripts" / script], cwd=source, check=True)
        attach_tests(source)
        settings += ["test", "-resultBundlePath", work / "UI.xcresult"]
    else:
        # A separate entry point gives tests access to the public adapters without
        # opening a second Core in the production app or reading its storage.
        shutil.copyfile(HERE / "Scenario.swift", source / "App/MineKnowledgeApp.swift")
        settings += ["build", "PRODUCT_BUNDLE_IDENTIFIER=" + DRIVER]
    log = work / (mode + ".log")
    with log.open("w") as output:
        run = subprocess.run(
            settings, stdout=output, stderr=subprocess.STDOUT, cwd=source, check=False
        )
    text = log.read_text()
    if run.returncode or "warning:" in text:
        print(
            "\n".join(
                line
                for line in text.splitlines()
                if "error:" in line or "warning:" in line
            )
        )
        raise RuntimeError(f"Check {log}")
    core = derived / "SourcePackages/checkouts/mk-core"
    if capture("git", "-C", core, "rev-parse", "HEAD") != CORE:
        raise ValueError("Unexpected Core checkout")
    if " -lMKCore " not in text or " -lMKCoreFake" in text:
        raise ValueError("The real MKCore product is required")
    app = derived / "Build/Products/Debug-iphonesimulator/MineKnowledge.app"
    print(f"{mode}: MKCore {VERSION} ({CORE})")
    return app, core


def check_ui(ios, work, udid):
    app, _ = build(ios, work, udid, "ui")
    summary = json.loads(
        capture(
            "xcrun",
            "xcresulttool",
            "get",
            "test-results",
            "summary",
            "--path",
            work / "UI.xcresult",
        )
    )
    if summary["passedTests"] != 2 or summary["totalTestCount"] != 2:
        raise ValueError("Expected two successful real app UI tests")
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != "com.mineknowledge.ios":
        raise ValueError("Unexpected app bundle")
    print("Real app UI 2/2")
    return info["CFBundleShortVersionString"]


def launch(udid, stage, address):
    result = subprocess.run(
        [*SIM, "launch", "--console", udid, DRIVER, stage, address],
        capture_output=True,
        text=True,
        check=True,
    )
    messages = [line for line in result.stdout.splitlines() if line.startswith("M3 ")]
    print("\n".join(messages))
    if f"M3 PASS {stage}" not in messages:
        raise RuntimeError(f"Simulator check failed during {stage}")


def exercise(ios, work, udid, stages):
    app, core = build(ios, work, udid, "driver")
    subprocess.run([*SIM, "install", udid, app], check=True)
    docs = Path(capture(*SIM, "get_app_container", udid, DRIVER, "data")) / "Documents"
    folder = docs / "folder/sub"
    folder.mkdir(parents=True)
    shutil.copyfile(core / "crates/api/fixtures/pdf/sample.pdf", folder / "sample.pdf")
    for name in ("text.pdf", "encrypted.pdf", "textless.pdf"):
        shutil.copyfile(core / "crates/pdf/tests/fixtures" / name, docs / name)

    for stage in ("openai", "anthropic"):
        with fixture() as address:
            launch(udid, stage, address)
            with urlopen(address + "/_stats", timeout=5) as response:
                check_requests(json.load(response), stage)
            stages.append(stage)
    # The original loopback endpoints have both stopped before relaunch.
    launch(udid, "offline", "offline")
    stages.append("offline")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ios", type=Path, help="Local mk-app-ios Git repository")
    parser.add_argument(
        "work", type=Path, help="New directory for logs, build and test data"
    )
    parser.add_argument(
        "--smoke", action="store_true", help="Only run the two real app UI tests"
    )
    args = parser.parse_args()
    ios, work = args.ios.resolve(), args.work.resolve()
    work.mkdir(parents=True)
    print(f"App {APP}, evidence in {work}")
    udid = capture(
        *SIM,
        "create",
        "MineKnowledge-M3-" + uuid.uuid4().hex[:8],
        "com.apple.CoreSimulator.SimDeviceType.iPhone-17",
        "com.apple.CoreSimulator.SimRuntime.iOS-27-0",
    )
    try:
        subprocess.run(
            [*SIM, "bootstatus", udid, "-b"], check=True, stdout=subprocess.DEVNULL
        )
        version = check_ui(ios, work, udid)
        if args.smoke:
            return
        stages = ["ui"]
        exercise(ios, work, udid, stages)
        subprocess.run(["bash", HERE / "upgrade/run.sh", ios, udid, work], check=True)
        stages.append("upgrade")
        if os.environ.get("GITHUB_ACTIONS") == "true":
            (work / "versions.lock").write_text(verified_versions(stages, version))
        print("M3 completed", *stages)
    finally:
        subprocess.run([*SIM, "delete", udid], check=True)


if __name__ == "__main__":
    main()
