#!/usr/bin/env python3
"""Generate the iOS runner without touching Android, then configure app identity."""
import json
import plistlib
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = "cn.personal.ledger.bookee"

def prepare():
    ios = ROOT / "ios"
    if not ios.exists():
        with tempfile.TemporaryDirectory() as tmp:
            project = Path(tmp) / "bookee"
            subprocess.run(["flutter", "create", "--no-pub", "--platforms=ios",
                            "--org", "cn.personal.ledger", "--project-name", "bookee", str(project)], check=True)
            shutil.copytree(project / "ios", ios)
    project = ios / "Runner.xcodeproj/project.pbxproj"
    text = project.read_text()
    # Keep Runner and RunnerTests identifiers stable on later generations.
    text = re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;', lambda m:
        'PRODUCT_BUNDLE_IDENTIFIER = ' + (BUNDLE + '.RunnerTests' if 'RunnerTests' in m[0] else BUNDLE) + ';', text)
    text = re.sub(r'IPHONEOS_DEPLOYMENT_TARGET = ([0-9.]+);',
                  lambda m: 'IPHONEOS_DEPLOYMENT_TARGET = ' + (m[1] if float(m[1]) >= 15 else '15.0') + ';', text)
    project.write_text(text)
    plist = ios / "Runner/Info.plist"
    data = plistlib.loads(plist.read_bytes())
    data.update(CFBundleDisplayName="小书账本", CFBundleName="小书账本")
    plist.write_bytes(plistlib.dumps(data, sort_keys=False))
    podfile = ios / "Podfile"
    if podfile.exists():
        s = podfile.read_text()
        s = re.sub(r"(?m)^\s*#?\s*platform :ios, ['\"][^'\"]+['\"]", "platform :ios, '15.0'", s)
        podfile.write_text(s)
    # Existing source icon is a simple original ledger pictogram, shared with source metadata.
    icons = ios / "Runner/Assets.xcassets/AppIcon.appiconset"
    catalog = json.loads((icons / "Contents.json").read_text())
    sips = shutil.which("sips")
    if sips is None:
        from brand_icon import render
    for item in catalog["images"]:
        name = item.get("filename")
        if not name:
            continue
        size = int(float(item["size"].split("x")[0]) * float(item.get("scale", "1x").rstrip("x")))
        if sips:
            subprocess.run([sips, "-z", str(size), str(size),
                            str(ROOT / "branding/bookee-icon.png"), "--out", str(icons / name)], check=True, stdout=subprocess.DEVNULL)
        else:
            render(icons / name, size)
    print("Prepared iOS runner:", BUNDLE)

if __name__ == "__main__":
    prepare()
