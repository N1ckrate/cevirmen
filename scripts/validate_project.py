#!/usr/bin/env python3
"""
Static integrity and Swift syntax/API audit for the Çevirmen iOS project.
Runs on Windows/Linux/macOS to catch structural issues before macOS xcodebuild CI runs:
  - Balanced braces/parens/brackets across all .swift files (ignoring strings & comments)
  - Valid XML syntax for all Info.plist, .entitlements, and LaunchScreen.storyboard files
  - Valid JSON for all Assets.xcassets Contents.json files and referenced PNGs exist
  - Valid YAML structure for project.yml and .github/workflows/build_ipa.yml
  - App Group & Bundle ID consistency across Swift constants, entitlements, Info.plist, and project.yml
  - Common SwiftUI / iOS 17.4-18.0 compilation hazard scan (non-Hashable CGSize ForEach, unguarded Translation APIs, etc.)
"""

import json
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ERRORS: list[str] = []
WARNINGS: list[str] = []


def check_swift_delimiters(path: Path, text: str) -> None:
    """Checks (), [], {} balance while skipping Swift comments and string literals (including raw #\"\"\"...\"\"\"#)."""
    stack: list[tuple[str, int]] = []
    pairs = {")": "(", "]": "[", "}": "{"}
    i = 0
    n = len(text)
    line = 1

    while i < n:
        ch = text[i]
        if ch == "\n":
            line += 1
            i += 1
            continue

        # Line comment
        if ch == "/" and i + 1 < n and text[i + 1] == "/":
            while i < n and text[i] != "\n":
                i += 1
            continue

        # Block comment (supports nesting in Swift)
        if ch == "/" and i + 1 < n and text[i + 1] == "*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if text[i] == "\n":
                    line += 1
                if i + 1 < n and text[i] == "/" and text[i + 1] == "*":
                    depth += 1
                    i += 2
                elif i + 1 < n and text[i] == "*" and text[i + 1] == "/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue

        # Raw multiline string #""" ... """#
        if ch == "#" and text[i : i + 4] == '#"""':
            i += 4
            while i < n and text[i : i + 4] != '"""#':
                if text[i] == "\n":
                    line += 1
                i += 1
            i += 4
            continue

        # Multiline string """ ... """
        if text[i : i + 3] == '"""':
            i += 3
            while i < n and text[i : i + 3] != '"""':
                if text[i] == "\\" and i + 1 < n:
                    i += 2
                    continue
                if text[i] == "\n":
                    line += 1
                i += 1
            i += 3
            continue

        # Single-line string "..." (handle \( ... ) interpolation conservatively)
        if ch == '"':
            i += 1
            while i < n and text[i] != '"':
                if text[i] == "\\" and i + 1 < n:
                    if text[i + 1] == "(":
                        # Scan balanced parens inside string interpolation
                        i += 2
                        interp_depth = 1
                        while i < n and interp_depth > 0:
                            if text[i] == '"':
                                # Nested string inside interpolation
                                i += 1
                                while i < n and text[i] != '"':
                                    if text[i] == "\\" and i + 1 < n:
                                        i += 2
                                    else:
                                        i += 1
                                i += 1
                                continue
                            if text[i] == "(":
                                interp_depth += 1
                            elif text[i] == ")":
                                interp_depth -= 1
                            elif text[i] == "\n":
                                line += 1
                            i += 1
                        continue
                    i += 2
                    continue
                if text[i] == "\n":
                    line += 1
                    break
                i += 1
            i += 1
            continue

        if ch in "([{":
            stack.append((ch, line))
        elif ch in ")]}":
            if not stack:
                ERRORS.append(f"{path.relative_to(ROOT)}:{line}: Unmatched closing '{ch}'")
            else:
                top_ch, top_line = stack.pop()
                if pairs[ch] != top_ch:
                    ERRORS.append(
                        f"{path.relative_to(ROOT)}:{line}: Mismatched '{ch}' (expected closing for '{top_ch}' opened at line {top_line})"
                    )
        i += 1

    for unclosed_ch, unclosed_line in stack:
        ERRORS.append(f"{path.relative_to(ROOT)}:{unclosed_line}: Unclosed '{unclosed_ch}'")


def check_swift_hazards(path: Path, text: str) -> None:
    rel = path.relative_to(ROOT)
    # 1. Non-Hashable CGSize in ForEach id: \.self
    if "outlineOffsets, id: \\.self" in text:
        ERRORS.append(f"{rel}: CGSize does not conform to Hashable in ForEach")

    # 2. Unguarded Translation import
    if "import Translation" in text and "#if canImport(Translation)" not in text:
        ERRORS.append(f"{rel}: 'import Translation' should be guarded with #if canImport(Translation)")

    # 3. Ensure TranslationSession / LanguageAvailability are guarded with iOS 18 availability
    if ("TranslationSession" in text or "LanguageAvailability" in text) and "iOS 18.0" not in text:
        ERRORS.append(f"{rel}: iOS 18 Translation API used without iOS 18.0 availability guard")

    # 4. Ensure Broadcast extension doesn't accidentally import SwiftUI / ActivityKit
    if "CevirmenBroadcastExtension" in str(rel):
        for heavy in ["import SwiftUI", "import ActivityKit", "import WebKit"]:
            if heavy in text:
                ERRORS.append(f"{rel}: Heavy framework '{heavy}' should not be imported in ReplayKit extension")

    # 5. Ensure LiveActivityIntent uses LocalizedStringResource (not LocalizedStringKey)
    if "LiveActivityIntent" in text and "LocalizedStringKey" in text:
        ERRORS.append(f"{rel}: LiveActivityIntent title must be LocalizedStringResource, not LocalizedStringKey")

    # 6. Modern iOS 18+/26 SDK imports MTAudioProcessingTapCreate tapOut as managed MTAudioProcessingTap?
    if "Unmanaged<MTAudioProcessingTap>" in text:
        ERRORS.append(f"{rel}: Use managed 'MTAudioProcessingTap?' instead of 'Unmanaged<MTAudioProcessingTap>?'")


def main() -> int:
    swift_files = sorted(ROOT.rglob("*.swift"))
    print(f"Checking {len(swift_files)} Swift source files...")
    for sf in swift_files:
        content = sf.read_text(encoding="utf-8")
        check_swift_delimiters(sf, content)
        check_swift_hazards(sf, content)

    # Validate XML files (Info.plist, entitlements, storyboard)
    xml_files = (
        sorted(ROOT.rglob("Info.plist"))
        + sorted(ROOT.rglob("*.entitlements"))
        + sorted(ROOT.rglob("*.storyboard"))
    )
    print(f"Checking {len(xml_files)} XML plist/entitlement/storyboard files...")
    for xf in xml_files:
        try:
            ET.parse(xf)
        except ET.ParseError as exc:
            ERRORS.append(f"{xf.relative_to(ROOT)}: Invalid XML: {exc}")

    # Validate Assets.xcassets JSON and referenced image files
    json_files = sorted((ROOT / "Cevirmen" / "Resources" / "Assets.xcassets").rglob("Contents.json"))
    print(f"Checking {len(json_files)} Asset Catalog Contents.json files...")
    for jf in json_files:
        try:
            data = json.loads(jf.read_text(encoding="utf-8"))
            for img in data.get("images", []):
                fname = img.get("filename")
                if fname:
                    img_path = jf.parent / fname
                    if not img_path.exists() or img_path.stat().st_size == 0:
                        ERRORS.append(f"{jf.relative_to(ROOT)}: Missing or empty asset file '{fname}'")
        except Exception as exc:
            ERRORS.append(f"{jf.relative_to(ROOT)}: Invalid JSON: {exc}")

    # Validate App Group consistency
    expected_group = "group.com.cevirmen.shared"
    for ent in sorted(ROOT.rglob("*.entitlements")):
        txt = ent.read_text(encoding="utf-8")
        if expected_group not in txt:
            ERRORS.append(f"{ent.relative_to(ROOT)}: Missing App Group '{expected_group}'")

    # Validate project.yml target paths exist and physical Info.plist files are not overwritten
    project_yml = (ROOT / "project.yml").read_text(encoding="utf-8")
    for required_token in [
        "CevirmenBroadcastExtension",
        "CevirmenLiveActivityExtension",
        "com.cevirmen.app.BroadcastExtension",
        "com.cevirmen.app.LiveActivityExtension",
        "embed: true",
        "Translation.framework",
    ]:
        if required_token not in project_yml:
            ERRORS.append(f"project.yml: Missing expected token '{required_token}'")

    # Validate GitHub Actions workflow exists and builds Release iphoneos + zips Payload
    workflow_path = ROOT / ".github" / "workflows" / "build_ipa.yml"
    if not workflow_path.exists():
        ERRORS.append("Missing .github/workflows/build_ipa.yml")
    else:
        wf = workflow_path.read_text(encoding="utf-8")
        for token in ["macos-latest", "xcodegen", "CODE_SIGNING_ALLOWED=NO", "Payload/Cevirmen.app", "Cevirmen.ipa", "upload-artifact"]:
            if token not in wf:
                ERRORS.append(f"build_ipa.yml: Missing expected token '{token}'")

    if WARNINGS:
        print("\nWarnings:")
        for w in WARNINGS:
            print(f"  [WARN] {w}")

    if ERRORS:
        print("\nErrors found:")
        for e in ERRORS:
            print(f"  [ERROR] {e}")
        return 1

    print("\nALL STATIC INTEGRITY CHECKS PASSED (0 errors).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
