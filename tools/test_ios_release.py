import plistlib
import tempfile
import unittest
import zipfile
from pathlib import Path
from ios_release import metadata

class IOSReleaseTest(unittest.TestCase):
    def test_metadata_and_wrong_platform(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)/"bookee.ipa"
            info = dict(CFBundleIdentifier="cn.personal.ledger.bookee", CFBundleDisplayName="小书账本",
                        CFBundleShortVersionString="0.1.10", CFBundleVersion="13",
                        CFBundleSupportedPlatforms=["iPhoneOS"], CFBundleExecutable="Runner", MinimumOSVersion="15.0")
            def make():
                with zipfile.ZipFile(path,"w") as z:
                    z.writestr("Payload/Runner.app/Info.plist",plistlib.dumps(info))
                    z.writestr("Payload/Runner.app/Runner",b"test")
            make()
            m,s = metadata(path,"0.1.10",13,"Flo-Ari/bookee")
            self.assertEqual(64,len(m["sha256"]))
            self.assertEqual("小书账本",s["apps"][0]["name"])
            self.assertEqual("小书账本",s["name"])
            self.assertEqual("cn.personal.ledger.bookee",s["apps"][0]["bundleIdentifier"])
            self.assertEqual(m["size"],s["apps"][0]["versions"][0]["size"])
            self.assertEqual(m["sha256"],s["apps"][0]["versions"][0]["sha256"])
            self.assertEqual(s["apps"][0]["iconURL"],"https://raw.githubusercontent.com/Flo-Ari/bookee/v0.1.10/branding/bookee-icon.png")
            info["CFBundleSupportedPlatforms"]=["iPhoneSimulator"]
            make()
            with self.assertRaises(ValueError):metadata(path,"0.1.10",13,"Flo-Ari/bookee")

if __name__=="__main__":
    unittest.main()
