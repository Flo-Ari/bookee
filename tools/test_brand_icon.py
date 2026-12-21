import hashlib
import tempfile
import zipfile
import unittest
from pathlib import Path
from PIL import Image
from brand_icon import MASTER, apply_android, apply_web
from verify_launcher_icon import verify

class BrandIconTest(unittest.TestCase):
    def test_platform_assets_are_generated_from_unchanged_master(self):
        before=hashlib.sha256(MASTER.read_bytes()).digest()
        self.assertEqual(hashlib.sha1(b"blob "+str(len(MASTER.read_bytes())).encode()+b"\0"+MASTER.read_bytes()).hexdigest(),"697d02a8d16e0d95abf6234d8b900f1faa2d58ba")
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            apply_android(root/'res')
            apply_web(root/'web')
            for path,size in (
                ('res/mipmap-mdpi/ic_launcher_glass20.png',48),
                ('res/mipmap-xxxhdpi/ic_launcher_glass20_round.png',192),
                ('res/drawable-nodpi/bookee_icon_foreground_glass20.png',432),
                ('web/icons/Icon-512.png',512),
                ('web/icons/Icon-maskable-192.png',192)):
                with Image.open(root/path) as image:
                    self.assertEqual(image.size,(size,size))
                    self.assertEqual(image.mode,'RGB')
                    self.assertTrue(any(r!=g or g!=b for r,g,b in image.getdata()))
                    self.assertGreater(len(image.getcolors(maxcolors=size*size)),16)
            self.assertIn('bookee_icon_foreground_glass20',(root/'res/mipmap-anydpi-v26/ic_launcher_glass20.xml').read_text())
        self.assertEqual(before,hashlib.sha256(MASTER.read_bytes()).digest())

    def test_apk_icon_verification_checks_actual_pixels(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            apply_android(root/'res')
            apk=root/'app.apk'
            with zipfile.ZipFile(apk,'w') as z:
                for png in (root/'res').rglob('*.png'):
                    z.write(png,png.relative_to(root))
            verify(apk)
            with zipfile.ZipFile(apk,'w') as z:
                z.writestr('res/old.png',b'')
            with self.assertRaises(Exception):
                verify(apk)
