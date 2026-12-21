#!/usr/bin/env python3
"""Validate an unsigned device IPA and generate release metadata for SideStore."""
import argparse
import datetime
import hashlib
import json
import plistlib
import re
import zipfile
from pathlib import Path

BUNDLE = "cn.personal.ledger.bookee"

def metadata(ipa, version, code, repo):
    tag = "v" + version
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or code < 1:
        raise ValueError("Invalid version")
    with zipfile.ZipFile(ipa) as z:
        plists = [p for p in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", p)]
        if len(plists) != 1 or any(p.endswith("/embedded.mobileprovision") for p in z.namelist()):
            raise ValueError("Expected a single unsigned app with no provisioning profile")
        p = plistlib.loads(z.read(plists[0]))
        expected = {"CFBundleIdentifier": BUNDLE, "CFBundleDisplayName": "小书记账",
                    "CFBundleShortVersionString": version, "CFBundleVersion": str(code)}
        if any(str(p.get(k)) != v for k,v in expected.items()) or "iPhoneOS" not in p.get("CFBundleSupportedPlatforms", []):
            raise ValueError("IPA identity, version or platform mismatch")
        if plists[0].rsplit("/", 1)[0] + "/" + p.get("CFBundleExecutable", "") not in z.namelist():
            raise ValueError("Missing app executable")
        minimum = p["MinimumOSVersion"]
    with ipa.open("rb") as f:
        sha = hashlib.file_digest(f, "sha256").hexdigest()
    size = ipa.stat().st_size
    if not 0 < size <= 200*1024*1024:
        raise ValueError("IPA exceeds allowed update size")
    manifest = dict(tag=tag, version=version, versionCode=code, asset=ipa.name, size=size,
                    sha256=sha, notes="需使用 SideStore 在本机签名。")
    base = f"https://github.com/{repo}"
    url = f"{base}/releases/download/{tag}/{ipa.name}"
    date = datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00","Z")
    item = dict(version=version, buildVersion=str(code), date=date, localizedDescription="bookee iOS", downloadURL=url,
                size=size, sha256=sha, minOSVersion=minimum)
    app = dict(name="小书记账", bundleIdentifier=BUNDLE, developerName="Flo-Ari",
               subtitle="离线个人记账", localizedDescription="本地 SQLite，Excel 迁移和手动云备份。",
               iconURL=f"https://raw.githubusercontent.com/{repo}/{tag}/branding/bookee-icon.png", tintColor="777777", category="utilities",
               appPermissions={"entitlements": [], "privacy": []},
               versions=[item], version=version, versionDate=date, versionDescription=item["localizedDescription"],
               downloadURL=url, size=size)
    source = dict(name="bookee", identifier=BUNDLE + ".source", sourceURL=f"{base}/releases/latest/download/sidestore.json",
                  website=base, apps=[app], news=[])
    return manifest, source

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--ipa", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--repo", default="Flo-Ari/bookee")
    args = parser.parse_args()
    root = Path(__file__).resolve().parents[1]
    v = re.search(r"^version:\s*(\d+\.\d+\.\d+)\+(\d+)$", (root / "pubspec.yaml").read_text(), re.M)
    manifest, source = metadata(args.ipa, v[1], int(v[2]), args.repo)
    args.out.mkdir(parents=True, exist_ok=True)
    for name, value in [("ios-update.json", manifest), ("sidestore.json", source)]:
        (args.out / name).write_text(json.dumps(value, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")
    print("Verified unsigned iPhoneOS IPA:", manifest["tag"], manifest["sha256"])

if __name__ == "__main__":
    main()
