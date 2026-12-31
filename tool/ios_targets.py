#!/usr/bin/env python3
"""Puts the extensions of yfcm into the Xcode project: widgets with controls, the camera of the Lock Screen, and the watch.

    python3 tool/ios_targets.py             writes ios/Runner.xcodeproj, as often as you like
    python3 tool/ios_targets.py --check     says whether the project is up to date, and changes nothing
    python3 tool/ios_targets.py --watch     also packs the watch app into the iPhone app
    python3 tool/ios_targets.py --id com.example.yfcm    another name for a build that you sign yourself

Everything that it adds has a number that begins with 5FCA, so it takes its own work out before it puts it in again. A file
that is added to a folder below is found by itself.
"""
import hashlib
import os
import re
import sys

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IOS = os.path.join(HERE, "ios")
PROJECT = os.path.join(IOS, "Runner.xcodeproj", "project.pbxproj")
SCHEME = os.path.join(IOS, "Runner.xcodeproj", "xcshareddata", "xcschemes", "YfcmWatch.xcscheme")
OURS = "5FCA"
RUNNER = "97C146ED1CF9000F007C117D"
RUNNER_GROUP = "97C146F01CF9000F007C117D"
RUNNER_SOURCES = "97C146EA1CF9000F007C117D"
MAIN_GROUP = "97C146E51CF9000F007C117D"
PRODUCTS = "97C146EF1CF9000F007C117D"
THIN = "3B06AD1E1E4923F5004D2608"
ROOT = "97C146E61CF9000F007C117D"
GENERATED = "9740EEB31CF90195004384FC"
RUNNER_CONFIGS = ["97C147061CF9000F007C117D", "97C147071CF9000F007C117D", "249021D4217E4FDB00AE95B9"]
CONFIGS = ["Debug", "Release", "Profile"]


def number(what):
    return OURS + hashlib.sha1(what.encode()).hexdigest()[:20].upper()


def swift(folder):
    return [f"{folder}/{f}" for f in sorted(os.listdir(os.path.join(IOS, folder))) if f.endswith(".swift")]


def quoted(v):
    return v if re.fullmatch(r"[A-Za-z0-9_./]+", v) else '"' + v.replace('"', '\\"') + '"'


class Project:
    def __init__(self, text):
        self.text = text
        self.clean()

    def clean(self):
        """Takes out all that an earlier run put in."""
        t = self.text
        t = re.sub(rf"^\t\t{OURS}[0-9A-F]{{20}} [^\n]*= \{{\n.*?^\t\t\}};\n", "", t, flags=re.M | re.S)
        t = re.sub(rf"^\t+{OURS}[0-9A-F]{{20}} = \{{\n.*?^\t+\}};\n", "", t, flags=re.M | re.S)
        t = re.sub(rf"^[^\n]*{OURS}[0-9A-F]{{20}}[^\n]*\n", "", t, flags=re.M)
        t = re.sub(r"^\t+(CODE_SIGN_ENTITLEMENTS = Runner/Runner\.entitlements|OTHER_LDFLAGS = [^\n]*LockedCameraCapture[^\n]*);\n", "", t, flags=re.M)
        self.text = t

    def add(self, section, body):
        mark = f"/* End {section} section */"
        if mark not in self.text:
            raise SystemExit(f"no {section} in the project")
        self.text = self.text.replace(mark, body + mark, 1)

    def into(self, owner, key, line, before=None):
        """Adds a line to a list of an object, at its end or before another entry."""
        start = re.search(rf"^\t\t{owner}(?: /\*[^\n]*\*/)? = \{{\n", self.text, flags=re.M)
        if not start:
            raise SystemExit(f"no object {owner}")
        end = self.text.index("\n\t\t};\n", start.start())
        body = self.text[start.start():end]
        found = re.search(rf"^(\t+){key} = \(\n(.*?)^\1\);", body, flags=re.M | re.S)
        if not found:
            raise SystemExit(f"no list {key} in {owner}")
        at = found.end(2)
        if before:
            at = body.index(before, found.start(2))
            at = body.rindex("\n", 0, at) + 1
        body = body[:at] + found[1] + "\t" + line + ",\n" + body[at:]
        self.text = self.text[:start.start()] + body + self.text[end:]

    def setting(self, config, line):
        start = self.text.index(f"\t\t{config} /*")
        at = self.text.index("buildSettings = {\n", start) + len("buildSettings = {\n")
        self.text = self.text[:at] + f"\t\t\t\t{line};\n" + self.text[at:]

    # ---- objects

    def file(self, path, kind, group, shown=None):
        n = number("file " + path)
        name = shown or os.path.basename(path)
        self.add("PBXFileReference", f"\t\t{n} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {kind}; "
                                     f"name = {quoted(name)}; path = {quoted(path)}; sourceTree = SOURCE_ROOT; }};\n")
        self.into(group, "children", f"{n} /* {name} */")
        return n

    def build(self, target, ref, name, phase, more=""):
        n = number(f"build {target} {name} {phase}")
        self.add("PBXBuildFile", f"\t\t{n} /* {name} in {phase} */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; {more}}};\n")
        return f"{n} /* {name} in {phase} */"

    def group(self, name):
        n = number("group " + name)
        self.add("PBXGroup", f"\t\t{n} /* {name} */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t);\n"
                             f"\t\t\tname = {name};\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
        self.into(MAIN_GROUP, "children", f"{n} /* {name} */", before="97C146EF1CF9000F007C117D")
        return n

    def target(self, name, kind, product, product_kind, files, resources, settings):
        t = number("target " + name)
        made = number("product " + name)
        self.add("PBXFileReference", f"\t\t{made} /* {product} */ = {{isa = PBXFileReference; explicitFileType = {quoted(product_kind)}; "
                                     f"includeInIndex = 0; path = {product}; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
        self.into(PRODUCTS, "children", f"{made} /* {product} */")
        phases = []
        for isa, title, refs in (("PBXSourcesBuildPhase", "Sources", files), ("PBXFrameworksBuildPhase", "Frameworks", []),
                                 ("PBXResourcesBuildPhase", "Resources", resources)):
            n = number(f"phase {name} {title}")
            rows = "".join(f"\t\t\t\t{self.build(name, ref, shown, title)},\n" for ref, shown in refs)
            self.add(isa, f"\t\t{n} /* {title} */ = {{\n\t\t\tisa = {isa};\n\t\t\tbuildActionMask = 2147483647;\n"
                          f"\t\t\tfiles = (\n{rows}\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
            phases.append(f"\t\t\t\t{n} /* {title} */,\n")
        configs = []
        for c in CONFIGS:
            n = number(f"config {name} {c}")
            now = dict(settings)
            if c == "Debug":
                now["SWIFT_OPTIMIZATION_LEVEL"] = "-Onone"
            rows = "".join(f"\t\t\t\t{k} = {quoted(v)};\n" for k, v in sorted(now.items()))
            self.add("XCBuildConfiguration",
                     f"\t\t{n} /* {c} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n"
                     f"\t\t\tbaseConfigurationReference = {GENERATED} /* Generated.xcconfig */;\n"
                     f"\t\t\tbuildSettings = {{\n{rows}\t\t\t}};\n\t\t\tname = {c};\n\t\t}};\n")
            configs.append(f"\t\t\t\t{n} /* {c} */,\n")
        lists = number("configs " + name)
        title = f'Build configuration list for PBXNativeTarget "{name}"'
        self.add("XCConfigurationList",
                 f"\t\t{lists} /* {title} */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n"
                 f"{''.join(configs)}\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
                 "\t\t\tdefaultConfigurationName = Release;\n\t\t};\n")
        self.add("PBXNativeTarget",
                 f"\t\t{t} /* {name} */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
                 f"\t\t\tbuildConfigurationList = {lists} /* {title} */;\n\t\t\tbuildPhases = (\n{''.join(phases)}\t\t\t);\n"
                 "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n"
                 f"\t\t\tname = {name};\n\t\t\tproductName = {name};\n\t\t\tproductReference = {made} /* {product} */;\n"
                 f"\t\t\tproductType = {quoted(kind)};\n\t\t}};\n")
        self.into(ROOT, "targets", f"{t} /* {name} */")
        return t, made

    def embed(self, name, target, made, product, title, spec, to):
        """Runner builds the target first and carries what comes out. This has to stand before Flutter thins the app, or Xcode
        finds a circle."""
        proxy, dep, phase = number("proxy " + name), number("dependency " + name), number("embed " + title)
        self.add("PBXContainerItemProxy",
                 f"\t\t{proxy} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n"
                 f"\t\t\tcontainerPortal = {ROOT} /* Project object */;\n\t\t\tproxyType = 1;\n"
                 f"\t\t\tremoteGlobalIDString = {target};\n\t\t\tremoteInfo = {name};\n\t\t}};\n")
        self.add("PBXTargetDependency",
                 f"\t\t{dep} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
                 f"\t\t\ttarget = {target} /* {name} */;\n\t\t\ttargetProxy = {proxy} /* PBXContainerItemProxy */;\n\t\t}};\n")
        self.into(RUNNER, "dependencies", f"{dep} /* PBXTargetDependency */")
        row = self.build("Runner", made, product, title, "settings = {ATTRIBUTES = (RemoveHeadersOnCopy, ); }; ")
        self.add("PBXCopyFilesBuildPhase",
                 f"\t\t{phase} /* {title} */ = {{\n\t\t\tisa = PBXCopyFilesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
                 f"\t\t\tdstPath = {quoted(to) if to else chr(34) * 2};\n\t\t\tdstSubfolderSpec = {spec};\n\t\t\tfiles = (\n\t\t\t\t{row},\n\t\t\t);\n"
                 f"\t\t\tname = {quoted(title)};\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
        self.into(RUNNER, "buildPhases", f"{phase} /* {title} */", before=THIN)


def make(text, watch, name_of_app):
    p = Project(text)
    if name_of_app:
        p.text = re.sub(r"(PRODUCT_BUNDLE_IDENTIFIER = )[\w.-]+?(\.RunnerTests)?;", rf"\g<1>{name_of_app}\g<2>;", p.text)
    app = re.search(r"INFOPLIST_FILE = Runner/Info\.plist;.*?PRODUCT_BUNDLE_IDENTIFIER = ([\w.-]+);", p.text, flags=re.S)[1]

    # What the app itself needs of it.
    shared_group, all_shared = p.group("Shared"), {}
    for f in swift("Shared"):
        all_shared[f] = p.file(f, "sourcecode.swift", shared_group)
    for f, ref in all_shared.items():
        p.into(RUNNER_SOURCES, "files", p.build("Runner", ref, os.path.basename(f), "Sources"))
    for f in ("Runner/Extras.swift", "Runner/Intents.swift"):
        ref = p.file(f, "sourcecode.swift", RUNNER_GROUP)
        p.into(RUNNER_SOURCES, "files", p.build("Runner", ref, os.path.basename(f), "Sources"))
    p.file("Runner/Runner.entitlements", "text.plist.entitlements", RUNNER_GROUP)
    for c in RUNNER_CONFIGS:
        # Only there since iOS 18, and yfcm runs since iOS 16.
        p.setting(c, 'OTHER_LDFLAGS = "$(inherited) -weak_framework LockedCameraCapture"')
        p.setting(c, "CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements")

    common = {
        "APPLICATION_EXTENSION_API_ONLY": "YES", "CODE_SIGN_STYLE": "Automatic", "GENERATE_INFOPLIST_FILE": "NO",
        "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks",
        "PRODUCT_NAME": "$(TARGET_NAME)", "SKIP_INSTALL": "YES", "SWIFT_VERSION": "5.0", "YFCM_ID": app,
        "CURRENT_PROJECT_VERSION": "$(FLUTTER_BUILD_NUMBER)", "MARKETING_VERSION": "$(FLUTTER_BUILD_NAME)",
        "CLANG_ENABLE_MODULES": "YES",
    }

    def named(paths, group):
        return [(p.file(f, "sourcecode.swift", group), os.path.basename(f)) for f in paths]

    def shared(*names):
        return [(all_shared[f"Shared/{n}.swift"], f"{n}.swift") for n in names]

    g = p.group("Widgets")
    files = shared("Shared", "CaptureIntent", "OneCamera") + named(swift("Widgets"), g)
    p.file("Widgets/Info.plist", "text.plist.xml", g)
    p.file("Widgets/Widgets.entitlements", "text.plist.entitlements", g)
    list_of_all = p.file("../assets/cameras.jsonl", "text", g)
    t, made = p.target("YfcmWidgets", "com.apple.product-type.app-extension", "YfcmWidgets.appex", "wrapper.app-extension",
                       files, [(list_of_all, "cameras.jsonl")],
                       {**common, "INFOPLIST_FILE": "Widgets/Info.plist", "PRODUCT_BUNDLE_IDENTIFIER": "$(YFCM_ID).widgets",
                        "CODE_SIGN_ENTITLEMENTS": "Widgets/Widgets.entitlements", "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
                        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "$(inherited) YFCM_WIDGETS"})
    p.embed("YfcmWidgets", t, made, "YfcmWidgets.appex", "Embed Foundation Extensions", 13, "")

    g = p.group("Capture")
    files = shared("Shared", "CaptureIntent") + named(swift("Capture"), g)
    p.file("Capture/Info.plist", "text.plist.xml", g)
    t, made = p.target("YfcmCapture", "com.apple.product-type.extensionkit-extension", "YfcmCapture.appex",
                       "wrapper.extensionkit-extension", files, [],
                       {**common, "INFOPLIST_FILE": "Capture/Info.plist", "PRODUCT_BUNDLE_IDENTIFIER": "$(YFCM_ID).capture",
                        "IPHONEOS_DEPLOYMENT_TARGET": "18.0"})
    p.embed("YfcmCapture", t, made, "YfcmCapture.appex", "Embed ExtensionKit Extensions", 16, "$(EXTENSIONS_FOLDER_PATH)")

    if swift("Watch"):
        g = p.group("Watch")
        files = named(swift("Watch"), g)
        p.file("Watch/Info.plist", "text.plist.xml", g)
        icons = p.file("Watch/Assets.xcassets", "folder.assetcatalog", g)
        own = {k: v for k, v in common.items() if k != "APPLICATION_EXTENSION_API_ONLY"}
        t, made = p.target("YfcmWatch", "com.apple.product-type.application", "YfcmWatch.app", "wrapper.application",
                           files, [(icons, "Assets.xcassets")],
                           {**own, "INFOPLIST_FILE": "Watch/Info.plist", "PRODUCT_BUNDLE_IDENTIFIER": "$(YFCM_ID).watchkitapp",
                            "SDKROOT": "watchos", "SUPPORTED_PLATFORMS": "watchos watchsimulator", "TARGETED_DEVICE_FAMILY": "4",
                            "WATCHOS_DEPLOYMENT_TARGET": "10.0", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
                            "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks"})
        if watch:
            p.embed("YfcmWatch", t, made, "YfcmWatch.app", "Embed Watch Content", 16, "$(CONTENTS_FOLDER_PATH)/Watch")
            # Flutter looks for this word in the project to know that a watch belongs to it.
            p.setting(number("config YfcmWatch Release"), f"INFOPLIST_KEY_WKCompanionAppBundleIdentifier = {app}")
        scheme(t)
    return p.text


def scheme(target):
    ref = (f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{target}" '
           'BuildableName = "YfcmWatch.app" BlueprintName = "YfcmWatch" ReferencedContainer = "container:Runner.xcodeproj">'
           "</BuildableReference>")
    global SCHEME_TEXT
    SCHEME_TEXT = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1510" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "NO" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref}
      </BuildableProductRunnable>
   </LaunchAction>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""


SCHEME_TEXT = ""


def main():
    words = sys.argv[1:]
    app = words[words.index("--id") + 1] if "--id" in words else None
    if app and not re.fullmatch(r"[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+", app):
        raise SystemExit("A name looks like com.example.yfcm")
    old = open(PROJECT, encoding="utf-8").read()
    new = make(old, "--watch" in words, app)
    if "--check" in words:
        same = new == old and open(SCHEME, encoding="utf-8").read() == SCHEME_TEXT
        print("The Xcode project is up to date." if same else "Run python3 tool/ios_targets.py")
        raise SystemExit(0 if same else 1)
    open(PROJECT, "w", encoding="utf-8").write(new)
    if SCHEME_TEXT:
        open(SCHEME, "w", encoding="utf-8").write(SCHEME_TEXT)
    print("The Xcode project is written.")


if __name__ == "__main__":
    main()
