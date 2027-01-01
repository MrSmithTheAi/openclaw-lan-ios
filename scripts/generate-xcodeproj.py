#!/usr/bin/env python3
"""Generates App/OpenClawLAN.xcodeproj (project.pbxproj).

The project is a plain Xcode project with one app target that depends on the
local Swift package at the repository root, which holds the protocol core.

Usage: python3 scripts/generate-xcodeproj.py
"""

from __future__ import annotations

import hashlib
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PROJECT_DIR = ROOT / "App" / "OpenClawLAN.xcodeproj"

BUNDLE_ID = "ai.openclaw.lan.app"
DEPLOYMENT_TARGET = "17.0"
SWIFT_VERSION = "6.0"
MARKETING_VERSION = "0.1.0"


def oid(*parts: str) -> str:
    """A stable 24 hex character object identifier."""
    digest = hashlib.sha256("::".join(parts).encode()).hexdigest()
    return digest[:24].upper()


APP_SOURCES = [
    "OpenClawLANApp.swift",
    "ChatModel.swift",
    "ChatView.swift",
    "KeychainCredentialStore.swift",
]

# Info.plist and the entitlements are referenced through build settings, not copied
# into the bundle, so they are file references only.
REFERENCED_SETTINGS_FILES = ["Info.plist", "OpenClawLAN.entitlements"]

# --- Object identifiers ------------------------------------------------------

PROJECT = oid("project")
MAIN_GROUP = oid("group", "main")
PRODUCTS_GROUP = oid("group", "products")
SOURCES_GROUP = oid("group", "sources")
RESOURCES_GROUP = oid("group", "resources")
PACKAGES_GROUP = oid("group", "packages")

TARGET = oid("target", "app")
PRODUCT_REF = oid("product", "app")
SOURCES_BUILD_PHASE = oid("phase", "sources")
FRAMEWORKS_BUILD_PHASE = oid("phase", "frameworks")
RESOURCES_BUILD_PHASE = oid("phase", "resources")
PROJECT_CONFIG_LIST = oid("configlist", "project")
TARGET_CONFIG_LIST = oid("configlist", "target")
PROJECT_DEBUG = oid("config", "project", "debug")
PROJECT_RELEASE = oid("config", "project", "release")
TARGET_DEBUG = oid("config", "target", "debug")
TARGET_RELEASE = oid("config", "target", "release")
PACKAGE_REF = oid("package", "openclawlan")
PACKAGE_PRODUCT = oid("packageproduct", "openclawlancore")
BUILD_FILE_SOURCES = [oid("buildfile", "sources", name) for name in APP_SOURCES]
FILE_REFS = [oid("fileref", "sources", name) for name in APP_SOURCES]
FILE_REFS_RESOURCES = [oid("fileref", "resources", name) for name in REFERENCED_SETTINGS_FILES]


def file_type(name: str) -> str:
    if name.endswith(".swift"):
        return "sourcecode.swift"
    if name.endswith(".plist"):
        return "text.plist.xml"
    if name.endswith(".entitlements"):
        return "text.plist.entitlements"
    return "text"


def build_settings(*, target: bool, debug: bool) -> list[str]:
    shared = [
        "ALWAYS_SEARCH_USER_PATHS = NO",
        "CLANG_ENABLE_MODULES = YES",
        "CLANG_ENABLE_OBJC_ARC = YES",
        "COPY_PHASE_STRIP = NO",
        "ENABLE_STRICT_OBJC_MSGSEND = YES",
        "ENABLE_USER_SCRIPT_SANDBOXING = YES",
        "GCC_C_LANGUAGE_STANDARD = gnu17",
        "IPHONEOS_DEPLOYMENT_TARGET = " + DEPLOYMENT_TARGET,
        "MTL_ENABLE_DEBUG_INFO = " + ("INCLUDE_SOURCE" if debug else "NO"),
        "SDKROOT = iphoneos",
        "SWIFT_STRICT_CONCURRENCY = complete",
        "SWIFT_VERSION = " + SWIFT_VERSION,
        # 1 = iPhone, 2 = iPad. Universal, so the app runs on both.
        # The value must be quoted: a bare comma is not valid in an old-style plist.
        'TARGETED_DEVICE_FAMILY = "1,2"',
    ]
    if target:
        shared += [
            "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon",
            "CODE_SIGN_ENTITLEMENTS = Sources/OpenClawLAN.entitlements",
            "CODE_SIGN_STYLE = Automatic",
            "CURRENT_PROJECT_VERSION = 1",
            "ENABLE_PREVIEWS = YES",
            "GENERATE_INFOPLIST_FILE = NO",
            "INFOPLIST_FILE = Sources/Info.plist",
            "INFOPLIST_KEY_CFBundleDisplayName = \"OpenClaw LAN\"",
            "INFOPLIST_KEY_UILaunchScreen_Generation = YES",
            "INFOPLIST_KEY_UISupportedInterfaceOrientations = \"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\"",
            "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = \"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\"",
            "MARKETING_VERSION = " + MARKETING_VERSION,
            "PRODUCT_BUNDLE_IDENTIFIER = " + BUNDLE_ID,
            "PRODUCT_NAME = \"OpenClaw LAN\"",
            "SWIFT_EMIT_LOC_STRINGS = YES",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS = " + ("DEBUG" if debug else ""),
        ]
    else:
        shared += [
            "DEBUG_INFORMATION_FORMAT = " + ("dwarf" if debug else "dwarf-with-dsym"),
            "ENABLE_TESTABILITY = " + ("YES" if debug else "NO"),
            "GCC_OPTIMIZATION_LEVEL = " + ("0" if debug else "s"),
            # Quoted: a bare value with spaces and parentheses is not valid plist.
            "GCC_PREPROCESSOR_DEFINITIONS = " + (
                "\"DEBUG=1 $(inherited)\"" if debug else "\"$(inherited)\""
            ),
            "ONLY_ACTIVE_ARCH = " + ("YES" if debug else "NO"),
            "SWIFT_OPTIMIZATION_LEVEL = " + ("-Onone" if debug else "-O"),
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS = " + ("DEBUG" if debug else ""),
        ]
    return shared


def render() -> str:
    lines: list[str] = []
    add = lines.append

    add("// !$*UTF8*$!")
    add("{")
    add("\tarchiveVersion = 1;")
    add("\tclasses = {")
    add("\t};")
    add("\tobjectVersion = 56;")
    add("\tobjects = {")

    # PBXBuildFile
    add("")
    add("/* Begin PBXBuildFile section */")
    for name, build_id, ref_id in zip(APP_SOURCES, BUILD_FILE_SOURCES, FILE_REFS):
        add(
            f"\t\t{build_id} /* {name} in Sources */ = {{isa = PBXBuildFile; "
            f"fileRef = {ref_id} /* {name} */; }};"
        )
    for name, ref_id in zip(REFERENCED_SETTINGS_FILES, FILE_REFS_RESOURCES):
        add(
            f"\t\t{ref_id} /* {name} */ = {{isa = PBXBuildFile; "
            f"fileRef = {ref_id} /* {name} */; }};"
        )
    add(
        f"\t\t{oid('buildfile', 'packageproduct')} /* OpenClawLANCore in Frameworks */ = "
        f"{{isa = PBXBuildFile; productRef = {PACKAGE_PRODUCT} /* OpenClawLANCore */; }};"
    )
    add("/* End PBXBuildFile section */")

    # PBXFileReference
    add("")
    add("/* Begin PBXFileReference section */")
    for name, ref_id in zip(APP_SOURCES, FILE_REFS):
        add(
            f"\t\t{ref_id} /* {name} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = {file_type(name)}; path = {name}; sourceTree = \"<group>\"; }};"
        )
    for name, ref_id in zip(REFERENCED_SETTINGS_FILES, FILE_REFS_RESOURCES):
        add(
            f"\t\t{ref_id} /* {name} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = {file_type(name)}; path = {name}; sourceTree = \"<group>\"; }};"
        )
    add(
        f"\t\t{PRODUCT_REF} /* OpenClaw LAN.app */ = {{isa = PBXFileReference; "
        f"explicitFileType = wrapper.application; includeInIndex = 0; "
        f"path = \"OpenClaw LAN.app\"; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    add("/* End PBXFileReference section */")

    # PBXFrameworksBuildPhase
    add("")
    add("/* Begin PBXFrameworksBuildPhase section */")
    add("\t\t" + FRAMEWORKS_BUILD_PHASE + " /* Frameworks */ = {")
    add("\t\t\tisa = PBXFrameworksBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    add(f"\t\t\t\t{oid('buildfile', 'packageproduct')} /* OpenClawLANCore in Frameworks */,")
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXFrameworksBuildPhase section */")

    # PBXGroup
    add("")
    add("/* Begin PBXGroup section */")
    add("\t\t" + MAIN_GROUP + " = {")
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add(f"\t\t\t\t{SOURCES_GROUP} /* Sources */,")
    add(f"\t\t\t\t{RESOURCES_GROUP} /* Resources */,")
    add(f"\t\t\t\t{PACKAGES_GROUP} /* Packages */,")
    add(f"\t\t\t\t{PRODUCTS_GROUP} /* Products */,")
    add("\t\t\t);")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    add("\t\t" + SOURCES_GROUP + " /* Sources */ = {")
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    for name, ref_id in zip(APP_SOURCES, FILE_REFS):
        add(f"\t\t\t\t{ref_id} /* {name} */,")
    add("\t\t\t);")
    add("\t\t\tpath = Sources;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    add("\t\t" + RESOURCES_GROUP + " /* Resources */ = {")
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add("\t\t\t);")
    add("\t\t\tname = Resources;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    add("\t\t" + PACKAGES_GROUP + " /* Packages */ = {")
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add(f"\t\t\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"..\" */,")
    add("\t\t\t);")
    add("\t\t\tname = Packages;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")

    add("\t\t" + PRODUCTS_GROUP + " /* Products */ = {")
    add("\t\t\tisa = PBXGroup;")
    add("\t\t\tchildren = (")
    add(f"\t\t\t\t{PRODUCT_REF} /* OpenClaw LAN.app */,")
    add("\t\t\t);")
    add("\t\t\tname = Products;")
    add("\t\t\tsourceTree = \"<group>\";")
    add("\t\t};")
    add("/* End PBXGroup section */")

    # PBXNativeTarget
    add("")
    add("/* Begin PBXNativeTarget section */")
    add("\t\t" + TARGET + " /* OpenClawLAN */ = {")
    add("\t\t\tisa = PBXNativeTarget;")
    add(f"\t\t\tbuildConfigurationList = {TARGET_CONFIG_LIST} /* Build configuration list for PBXNativeTarget \"OpenClawLAN\" */;")
    add("\t\t\tbuildPhases = (")
    add(f"\t\t\t\t{SOURCES_BUILD_PHASE} /* Sources */,")
    add(f"\t\t\t\t{FRAMEWORKS_BUILD_PHASE} /* Frameworks */,")
    add(f"\t\t\t\t{RESOURCES_BUILD_PHASE} /* Resources */,")
    add("\t\t\t);")
    add("\t\t\tbuildRules = (")
    add("\t\t\t);")
    add("\t\t\tdependencies = (")
    add("\t\t\t);")
    add("\t\t\tname = OpenClawLAN;")
    add(f"\t\t\tproductName = OpenClawLAN;")
    add(f"\t\t\tproductReference = {PRODUCT_REF} /* OpenClaw LAN.app */;")
    add("\t\t\tproductType = \"com.apple.product-type.application\";")
    add("\t\t};")
    add("/* End PBXNativeTarget section */")

    # PBXProject
    add("")
    add("/* Begin PBXProject section */")
    add("\t\t" + PROJECT + " /* Project object */ = {")
    add("\t\t\tisa = PBXProject;")
    add("\t\t\tattributes = {")
    add("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    add("\t\t\t\tLastSwiftUpdateCheck = 1600;")
    add("\t\t\t\tLastUpgradeCheck = 1600;")
    add("\t\t\t\tTargetAttributes = {")
    add(f"\t\t\t\t\t{TARGET} = {{")
    add("\t\t\t\t\t\tCreatedOnToolsVersion = 16.0;")
    add("\t\t\t\t\t};")
    add("\t\t\t\t};")
    add("\t\t\t};")
    add(f"\t\t\tbuildConfigurationList = {PROJECT_CONFIG_LIST} /* Build configuration list for PBXProject \"OpenClawLAN\" */;")
    add("\t\t\tcompatibilityVersion = \"Xcode 15.0\";")
    add("\t\t\tdevelopmentRegion = en;")
    add("\t\t\thasScannedForEncodings = 0;")
    add("\t\t\tknownRegions = (")
    add("\t\t\t\ten,")
    add("\t\t\t\tBase,")
    add("\t\t\t);")
    add(f"\t\t\tmainGroup = {MAIN_GROUP};")
    add(f"\t\t\tpackageReferences = (")
    add(f"\t\t\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"..\" */,")
    add("\t\t\t);")
    add(f"\t\t\tproductRefGroup = {PRODUCTS_GROUP} /* Products */;")
    add("\t\t\tprojectDirPath = \"\";")
    add("\t\t\tprojectRoot = \"\";")
    add("\t\t\ttargets = (")
    add(f"\t\t\t\t{TARGET} /* OpenClawLAN */,")
    add("\t\t\t);")
    add("\t\t};")
    add("/* End PBXProject section */")

    # PBXResourcesBuildPhase
    add("")
    add("/* Begin PBXResourcesBuildPhase section */")
    add("\t\t" + RESOURCES_BUILD_PHASE + " /* Resources */ = {")
    add("\t\t\tisa = PBXResourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXResourcesBuildPhase section */")

    # PBXSourcesBuildPhase
    add("")
    add("/* Begin PBXSourcesBuildPhase section */")
    add("\t\t" + SOURCES_BUILD_PHASE + " /* Sources */ = {")
    add("\t\t\tisa = PBXSourcesBuildPhase;")
    add("\t\t\tbuildActionMask = 2147483647;")
    add("\t\t\tfiles = (")
    for name, build_id in zip(APP_SOURCES, BUILD_FILE_SOURCES):
        add(f"\t\t\t\t{build_id} /* {name} in Sources */,")
    add("\t\t\t);")
    add("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    add("\t\t};")
    add("/* End PBXSourcesBuildPhase section */")

    # XCBuildConfiguration
    add("")
    add("/* Begin XCBuildConfiguration section */")
    for config_id, label, is_target, debug in (
        (PROJECT_DEBUG, "Debug", False, True),
        (PROJECT_RELEASE, "Release", False, False),
        (TARGET_DEBUG, "Debug", True, True),
        (TARGET_RELEASE, "Release", True, False),
    ):
        add(f"\t\t{config_id} /* {label} */ = {{")
        add("\t\t\tisa = XCBuildConfiguration;")
        add("\t\t\tbuildSettings = {")
        for setting in build_settings(target=is_target, debug=debug):
            add(f"\t\t\t\t{setting};")
        add("\t\t\t};")
        add(f"\t\t\tname = {label};")
        add("\t\t};")
    add("/* End XCBuildConfiguration section */")

    # XCConfigurationList
    add("")
    add("/* Begin XCConfigurationList section */")
    add(f"\t\t{PROJECT_CONFIG_LIST} /* Build configuration list for PBXProject \"OpenClawLAN\" */ = {{")
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add(f"\t\t\t\t{PROJECT_DEBUG} /* Debug */,")
    add(f"\t\t\t\t{PROJECT_RELEASE} /* Release */,")
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add(f"\t\t{TARGET_CONFIG_LIST} /* Build configuration list for PBXNativeTarget \"OpenClawLAN\" */ = {{")
    add("\t\t\tisa = XCConfigurationList;")
    add("\t\t\tbuildConfigurations = (")
    add(f"\t\t\t\t{TARGET_DEBUG} /* Debug */,")
    add(f"\t\t\t\t{TARGET_RELEASE} /* Release */,")
    add("\t\t\t);")
    add("\t\t\tdefaultConfigurationIsVisible = 0;")
    add("\t\t\tdefaultConfigurationName = Release;")
    add("\t\t};")
    add("/* End XCConfigurationList section */")

    # XCLocalSwiftPackageReference
    add("")
    add("/* Begin XCLocalSwiftPackageReference section */")
    add(f"\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"..\" */ = {{")
    add("\t\t\tisa = XCLocalSwiftPackageReference;")
    add("\t\t\trelativePath = ..;")
    add("\t\t};")
    add("/* End XCLocalSwiftPackageReference section */")

    # XCSwiftPackageProductDependency
    add("")
    add("/* Begin XCSwiftPackageProductDependency section */")
    add(f"\t\t{PACKAGE_PRODUCT} /* OpenClawLANCore */ = {{")
    add("\t\t\tisa = XCSwiftPackageProductDependency;")
    add("\t\t\tproductName = OpenClawLANCore;")
    add("\t\t};")
    add("/* End XCSwiftPackageProductDependency section */")

    add("\t};")
    add(f"\trootObject = {PROJECT} /* Project object */;")
    add("}")

    return "\n".join(lines) + "\n"


def render_scheme() -> str:
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{TARGET}"
               BuildableName = "OpenClaw LAN.app"
               BlueprintName = "OpenClawLAN"
               ReferencedContainer = "container:OpenClawLAN.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{TARGET}"
            BuildableName = "OpenClaw LAN.app"
            BlueprintName = "OpenClawLAN"
            ReferencedContainer = "container:OpenClawLAN.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{TARGET}"
            BuildableName = "OpenClaw LAN.app"
            BlueprintName = "OpenClawLAN"
            ReferencedContainer = "container:OpenClawLAN.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"></AnalyzeAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"></ArchiveAction>
</Scheme>
"""


def main() -> int:
    project_dir = PROJECT_DIR
    (project_dir / "xcshareddata" / "xcschemes").mkdir(parents=True, exist_ok=True)

    pbxproj = render()
    (project_dir / "project.pbxproj").write_text(pbxproj)

    workspace = project_dir / "project.xcworkspace"
    workspace.mkdir(parents=True, exist_ok=True)
    (workspace / "contents.xcworkspacedata").write_text(
        """<?xml version="1.0" encoding="UTF-8"?>
<Workspace version = "1.0">
   <FileRef location = "self:">
   </FileRef>
</Workspace>
"""
    )

    (project_dir / "xcshareddata" / "xcschemes" / "OpenClawLAN.xcscheme").write_text(render_scheme())

    validate(pbxproj)
    print(f"wrote {project_dir}")
    return 0


def validate(pbxproj: str) -> None:
    """Checks the generated project parses as an old-style plist.

    Xcode refuses to open a project whose plist is malformed, and the failure
    message points at a line number without saying what is wrong. This catches
    the common case: an unquoted value containing a comma or spaces.
    """
    import os
    import re
    import shutil
    import subprocess

    # An old-style plist value must be a quoted string or a bare token.
    allowed = re.compile(r'^[A-Za-z0-9_./$:+-]+$')
    problems: list[str] = []
    in_settings = False
    for number, line in enumerate(pbxproj.splitlines(), start=1):
        stripped = line.strip()
        if stripped.startswith("buildSettings = {"):
            in_settings = True
            continue
        if in_settings and stripped == "};":
            in_settings = False
            continue
        if not in_settings:
            continue
        match = re.match(r"^\s+([A-Za-z_][A-Za-z0-9_]*) = (.*);$", line)
        if not match:
            continue
        value = match.group(2).strip()
        if value.startswith('"'):
            continue
        if value == "":
            continue
        if not allowed.match(value):
            problems.append(f"line {number}: unquoted value {value!r}")

    if problems:
        raise SystemExit(
            "Generated project has invalid plist values:\n  "
            + "\n  ".join(problems)
            + "\n\nQuote any value containing a comma, spaces, or parentheses."
        )

    # Confirm the real parser agrees, when it is available.
    # plutil ships with macOS only; on Linux this check simply does not run.
    if shutil.which("plutil") is None:
        return

    import tempfile

    with tempfile.NamedTemporaryFile("w", suffix=".pbxproj", delete=False) as handle:
        handle.write(pbxproj)
        temp_path = handle.name

    try:
        result = subprocess.run(
            ["plutil", "-lint", temp_path],
            capture_output=True,
        )
    finally:
        try:
            os.unlink(temp_path)
        except OSError:
            pass

    output = (result.stdout + result.stderr).decode(errors="replace")
    if result.returncode != 0 and "OK" not in output:
        raise SystemExit(
            "plutil rejected the generated project:\n" + output.strip()
        )


if __name__ == "__main__":
    sys.exit(main())
