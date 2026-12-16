import copy
import json
import plistlib
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

TARGET = "MineKnowledgeFoundationTests"


def prepare(snapshot, core_version):
    project = snapshot / "MineKnowledge.xcodeproj"
    lock = project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    pins = json.loads(lock.read_text())["pins"]
    (core,) = (pin for pin in pins if pin["identity"] == "mk-core")
    if core["state"]["version"] != core_version:
        raise SystemExit(f"Expected locked mk-core {core_version}")

    schemes = project / "xcshareddata/xcschemes"
    scheme = ET.parse(schemes / "MineKnowledge Fake.xcscheme")
    root = scheme.getroot()
    (test,) = root.findall("TestAction")
    test.set("shouldUseLaunchSchemeArgsEnv", "NO")
    (testables,) = test.findall("Testables")
    for item in list(testables):
        (reference,) = item.findall("BuildableReference")
        if reference.get("BlueprintName") != TARGET:
            testables.remove(item)
    (unit_test,) = testables.findall("TestableReference/BuildableReference")
    (entry,) = root.findall("BuildAction/BuildActionEntries/BuildActionEntry")
    (app,) = entry.findall("BuildableReference")
    entry.remove(app)
    entry.append(copy.deepcopy(unit_test))
    for action in list(root):
        if action.tag not in ("BuildAction", "TestAction"):
            root.remove(action)
    scheme.write(schemes / "M3Upgrade.xcscheme", encoding="UTF-8", xml_declaration=True)


def configure(products, state):
    (source,) = products.glob("M3Upgrade*.xctestrun")
    with source.open("rb") as stream:
        run = plistlib.load(stream)
    targets = [value for name, value in run.items() if name != "__xctestrun_metadata__"]
    (target,) = targets
    if target["BlueprintName"] != TARGET or not target["TestHostPath"].endswith(
        "/Agents/xctest"
    ):
        raise SystemExit("Expected only the non-hosted upgrade test bundle")
    target["EnvironmentVariables"]["MK_UPGRADE_ROOT"] = str(state)
    with (products / "M3Upgrade.xctestrun").open("wb") as stream:
        plistlib.dump(run, stream)


def booted(udid):
    devices = json.load(sys.stdin)["devices"]
    if not any(
        device["udid"] == udid and device["state"] == "Booted"
        for runtime, entries in devices.items()
        if ".iOS-" in runtime
        for device in entries
    ):
        raise SystemExit("The supplied UDID must name a booted dedicated iOS simulator")


def passed(method):
    result = json.load(sys.stdin)
    if result["totalTestCount"] != 1 or result["passedTests"] != 1:
        raise SystemExit(f"Expected exactly one passing XCTest for {method}")


command, *args = sys.argv[1:]
if command == "prepare":
    prepare(Path(args[0]), args[1])
elif command == "configure":
    configure(Path(args[0]), Path(args[1]))
elif command == "booted":
    booted(*args)
elif command == "passed":
    passed(*args)
else:
    raise SystemExit("Invalid upgrade harness command")
