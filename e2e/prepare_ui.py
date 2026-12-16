"""Attach the integration tests to the unmodified real app in a disposable archive."""

import json
import plistlib
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def attach_tests(archive):
    project = archive / "MineKnowledge.xcodeproj"
    pbx = project / "project.pbxproj"
    graph = json.loads(
        subprocess.check_output(["plutil", "-convert", "json", "-o", "-", pbx])
    )
    objects = graph["objects"]
    root = objects[graph["rootObject"]]
    targets = {objects[t]["name"]: t for t in root["targets"]}
    real = targets["MineKnowledge"]
    test_id = targets["MineKnowledgeFakeUITests"]
    target = objects[test_id]
    name = "RealAppUITests"
    target["name"] = target["productName"] = name
    objects[target["productReference"]]["path"] = name + ".xctest"
    root["attributes"]["TargetAttributes"][test_id]["TestTargetID"] = real
    dependency = objects[target["dependencies"][0]]
    dependency["target"] = real
    dependency.pop("targetProxy")
    for config in objects[target["buildConfigurationList"]]["buildConfigurations"]:
        settings = objects[config]["buildSettings"]
        settings.update(
            TEST_TARGET_NAME="MineKnowledge",
            PRODUCT_NAME=name,
            PRODUCT_BUNDLE_IDENTIFIER="com.mineknowledge.m3.uitests",
        )

    # Keep the test bundle's build settings, with only the new black-box cases.
    phase = objects[target["buildPhases"][0]]
    file_id = phase["files"][0]
    phase["files"] = [file_id]
    source = objects[objects[file_id]["fileRef"]]
    source.update(path=name + ".swift", sourceTree="SOURCE_ROOT")
    shutil.copyfile(Path(__file__).with_name(source["path"]), archive / source["path"])
    pbx.write_bytes(plistlib.dumps(graph))

    scheme = project / "xcshareddata/xcschemes/MineKnowledge.xcscheme"
    xml = ET.parse(scheme)
    (testables,) = xml.findall("TestAction/Testables")
    test = ET.SubElement(testables, "TestableReference", skipped="NO")
    ET.SubElement(
        test,
        "BuildableReference",
        BuildableIdentifier="primary",
        BlueprintIdentifier=test_id,
        BuildableName=name + ".xctest",
        BlueprintName=name,
        ReferencedContainer="container:MineKnowledge.xcodeproj",
    )
    xml.write(scheme, encoding="UTF-8", xml_declaration=True)


if __name__ == "__main__":
    attach_tests(Path(sys.argv[1]))
