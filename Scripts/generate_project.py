#!/usr/bin/env python3
"""Writes VitalIntelligence.xcodeproj (targets, schemes) using folder-synchronized groups,
so new source files are picked up without regenerating. Run from anywhere."""
import hashlib, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PROJ = os.path.join(ROOT, "VitalIntelligence.xcodeproj")
ID = "com.vitalintelligence.app"

def uid(*parts): return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()

def q(v):
    if isinstance(v, dict): return "{" + "".join(f"{q(k)} = {q(x)};" for k, x in v.items()) + "}"
    if isinstance(v, list): return "(" + "".join(f"{q(x)}," for x in v) + ")"
    return '"' + str(v).replace("\\", "\\\\").replace('"', '\\"') + '"'

objects = {}
def add(key, isa, **fields):
    objects[key] = {"isa": isa, **fields}
    return key

def folder(path): return add(uid("group", path), "PBXFileSystemSynchronizedRootGroup", path=path, sourceTree="<group>")

PROJECT = uid("project")
PACKAGE = add(uid("package"), "XCLocalSwiftPackageReference", relativePath="VitalCore")

IOS = {"SDKROOT": "iphoneos", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "TARGETED_DEVICE_FAMILY": "1",
       "IPHONEOS_DEPLOYMENT_TARGET": "18.0"}
WATCH = {"SDKROOT": "watchos", "SUPPORTED_PLATFORMS": "watchos watchsimulator", "TARGETED_DEVICE_FAMILY": "4",
         "WATCHOS_DEPLOYMENT_TARGET": "11.0"}
HEALTH_TEXT = {
    "INFOPLIST_KEY_NSHealthShareUsageDescription": "Reads the heart, activity, sleep, respiratory and body records you allow, to show your trends and wellness estimates on this device.",
    "INFOPLIST_KEY_NSHealthUpdateUsageDescription": "Saves workouts you start and choose to keep to Apple Health.",
}

targets = {}
def target(name, product_type, ext, bundle, platform, folders, packages, settings, deps=(), embeds=()):
    key = uid("target", name)
    product = add(uid("product", name), "PBXFileReference", explicitFileType={
        "app": "wrapper.application", "appex": "wrapper.app-extension", "xctest": "wrapper.cfbundle"}[ext],
        includeInIndex="0", path=f"{name}.{ext}", sourceTree="BUILT_PRODUCTS_DIR")
    product_deps, framework_files = [], []
    for p in packages:
        dep = add(uid("pkgdep", name, p), "XCSwiftPackageProductDependency", package=PACKAGE, productName=p)
        product_deps.append(dep)
        framework_files.append(add(uid("pkgfile", name, p), "PBXBuildFile", productRef=dep))
    phases = [add(uid("sources", name), "PBXSourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0"),
              add(uid("frameworks", name), "PBXFrameworksBuildPhase", buildActionMask="2147483647", files=framework_files, runOnlyForDeploymentPostprocessing="0"),
              add(uid("resources", name), "PBXResourcesBuildPhase", buildActionMask="2147483647", files=[], runOnlyForDeploymentPostprocessing="0")]
    for phase_name, spec, path, children in embeds:
        files = [add(uid("embedfile", name, c), "PBXBuildFile", fileRef=uid("product", c),
                     settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]}) for c in children]
        phases.append(add(uid("embed", name, phase_name), "PBXCopyFilesBuildPhase", buildActionMask="2147483647",
                          dstPath=path, dstSubfolderSpec=spec, files=files, name=phase_name, runOnlyForDeploymentPostprocessing="0"))
    dependencies = []
    for d in deps:
        proxy = add(uid("proxy", name, d), "PBXContainerItemProxy", containerPortal=PROJECT, proxyType="1",
                    remoteGlobalIDString=uid("target", d), remoteInfo=d)
        dependencies.append(add(uid("dep", name, d), "PBXTargetDependency", target=uid("target", d), targetProxy=proxy))
    base = {"PRODUCT_NAME": "$(TARGET_NAME)", "PRODUCT_BUNDLE_IDENTIFIER": bundle, "GENERATE_INFOPLIST_FILE": "YES",
            "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "MARKETING_VERSION": "1.0",
            "SWIFT_VERSION": "6.0", **platform, **settings}
    configs = [add(uid("config", name, c), "XCBuildConfiguration", name=c, buildSettings=base) for c in ("Debug", "Release")]
    clist = add(uid("configlist", name), "XCConfigurationList", buildConfigurations=configs,
                defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
    add(key, "PBXNativeTarget", name=name, productName=name, productReference=product,
        productType=f"com.apple.product-type.{product_type}", buildConfigurationList=clist, buildPhases=phases,
        buildRules=[], dependencies=dependencies, fileSystemSynchronizedGroups=[uid("group", f) for f in folders],
        packageProductDependencies=product_deps)
    targets[name] = (key, ext)

for f in ["iOSApp", "WatchApp", "AppShared", "Widgets", "WatchWidgets", "UITests", "WatchUITests", "VitalCore/Tests/VitalCoreTests"]:
    folder(f)

APP, WAPP, WID, WWID = "VitalIntelligence", "VitalIntelligenceWatch", "VitalIntelligenceWidgets", "VitalIntelligenceWatchWidgets"
EXT = {"SKIP_INSTALL": "YES", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]}
APPRUN = {"LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
          "INFOPLIST_KEY_CFBundleDisplayName": "Vital"}

target(APP, "application", "app", ID, IOS, ["iOSApp", "AppShared"], ["VitalCore", "VitalUI"], {
    **APPRUN, **HEALTH_TEXT, "CODE_SIGN_ENTITLEMENTS": "Config/App.entitlements",
    "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight",
}, deps=[WAPP, WID], embeds=[("Embed Watch Content", "16", "$(CONTENTS_FOLDER_PATH)/Watch", [WAPP]),
                             ("Embed Foundation Extensions", "13", "", [WID])])
target(WAPP, "application", "app", ID + ".watchkitapp", WATCH, ["WatchApp", "AppShared"], ["VitalCore", "VitalUI"], {
    **APPRUN, **HEALTH_TEXT, "CODE_SIGN_ENTITLEMENTS": "Config/Watch.entitlements", "INFOPLIST_FILE": "Config/Watch-Info.plist",
    "INFOPLIST_KEY_WKCompanionAppBundleIdentifier": ID, "SKIP_INSTALL": "YES",
}, deps=[WWID], embeds=[("Embed Foundation Extensions", "13", "", [WWID])])
target(WID, "app-extension", "appex", ID + ".widgets", IOS, ["Widgets"], ["VitalCore", "VitalUI"], {
    **EXT, "CODE_SIGN_ENTITLEMENTS": "Config/Widgets.entitlements", "INFOPLIST_FILE": "Config/Widgets-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Vital"})
target(WWID, "app-extension", "appex", ID + ".watchkitapp.widgets", WATCH, ["WatchWidgets"], ["VitalCore"], {
    **EXT, "CODE_SIGN_ENTITLEMENTS": "Config/Widgets.entitlements", "INFOPLIST_FILE": "Config/Widgets-Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": "Vital"})
target("VitalIntelligenceTests", "bundle.unit-test", "xctest", ID + ".tests", IOS, ["VitalCore/Tests/VitalCoreTests"], ["VitalCore"], {})
target("VitalIntelligenceUITests", "bundle.ui-testing", "xctest", ID + ".uitests", IOS, ["UITests"], [], {"TEST_TARGET_NAME": APP}, deps=[APP])
target("VitalIntelligenceWatchUITests", "bundle.ui-testing", "xctest", ID + ".watchuitests", WATCH, ["WatchUITests"], [], {"TEST_TARGET_NAME": WAPP}, deps=[WAPP])

products = add(uid("products"), "PBXGroup", children=[uid("product", n) for n in targets], name="Products", sourceTree="<group>")
main = add(uid("main"), "PBXGroup", sourceTree="<group>", children=[
    k for k, v in objects.items() if v["isa"] == "PBXFileSystemSynchronizedRootGroup"] + [products])
common = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
          "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES", "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "NO"}
debug = {**common, "ENABLE_TESTABILITY": "YES", "SWIFT_OPTIMIZATION_LEVEL": "-Onone", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
         "ONLY_ACTIVE_ARCH": "YES", "DEBUG_INFORMATION_FORMAT": "dwarf", "GCC_OPTIMIZATION_LEVEL": "0"}
release = {**common, "SWIFT_COMPILATION_MODE": "wholemodule", "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym"}
plist = add(uid("projectconfigs"), "XCConfigurationList", defaultConfigurationIsVisible="0", defaultConfigurationName="Release",
            buildConfigurations=[add(uid("pc", "Debug"), "XCBuildConfiguration", name="Debug", buildSettings=debug),
                                 add(uid("pc", "Release"), "XCBuildConfiguration", name="Release", buildSettings=release)])
add(PROJECT, "PBXProject", attributes={"BuildIndependentTargetsInParallel": "1", "LastUpgradeCheck": "2720",
    "TargetAttributes": {uid("target", "VitalIntelligenceUITests"): {"TestTargetID": uid("target", APP)},
                         uid("target", "VitalIntelligenceWatchUITests"): {"TestTargetID": uid("target", WAPP)}}},
    buildConfigurationList=plist, developmentRegion="en", hasScannedForEncodings="0", knownRegions=["en", "Base"],
    mainGroup=main, packageReferences=[PACKAGE], productRefGroup=products, projectDirPath="", projectRoot="",
    preferredProjectObjectVersion="77", targets=[t[0] for t in targets.values()])

os.makedirs(os.path.join(PROJ, "xcshareddata", "xcschemes"), exist_ok=True)
with open(os.path.join(PROJ, "project.pbxproj"), "w") as f:
    f.write("// !$*UTF8*$!\n{archiveVersion = 1; classes = {}; objectVersion = 77; objects = {\n")
    for k, v in objects.items(): f.write(f"{k} = {q(v)};\n")
    f.write(f"}}; rootObject = {PROJECT};}}\n")

def ref(name):
    key, ext = targets[name]
    return (f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{key}" BuildableName="{name}.{ext}" '
            f'BlueprintName="{name}" ReferencedContainer="container:VitalIntelligence.xcodeproj"></BuildableReference>')

def scheme(name, run, tests):
    testables = "".join(f'<TestableReference skipped="NO">{ref(t)}</TestableReference>' for t in tests)
    with open(os.path.join(PROJ, "xcshareddata", "xcschemes", f"{name}.xcscheme"), "w") as f:
        f.write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2720" version="1.7">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries>
<BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref(run)}</BuildActionEntry>
</BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables>{testables}</Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES">
<BuildableProductRunnable runnableDebuggingMode="0">{ref(run)}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" useCustomWorkingDirectory="NO"><BuildableProductRunnable runnableDebuggingMode="0">{ref(run)}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"></AnalyzeAction>
<ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"></ArchiveAction>
</Scheme>
''')

scheme(APP, APP, ["VitalIntelligenceTests", "VitalIntelligenceUITests"])
scheme(WAPP, WAPP, ["VitalIntelligenceWatchUITests"])
print("wrote", PROJ)
