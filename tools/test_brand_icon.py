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
        self.assertEqual(hashlib.sha1(b"blob "+str(len(MASTER.read_bytes())).encode()+b"\0"+MASTER.read_bytes()).hexdigest(),"b1f54d7fdc9580cbaa6a718a62929032b183476a")
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            apply_android(root/'res')
            apply_web(root/'web')
            for path,size in (
                ('res/mipmap-mdpi/ic_launcher_glass21.png',48),
                ('res/mipmap-xxxhdpi/ic_launcher_glass21_round.png',192),
                ('res/drawable-nodpi/bookee_icon_foreground_glass21.png',432),
                ('web/icons/Icon-512.png',512),
                ('web/icons/Icon-maskable-192.png',192)):
                with Image.open(root/path) as image:
                    self.assertEqual(image.size,(size,size))
                    self.assertEqual(image.mode,'RGB')
                    self.assertTrue(any(r!=g or g!=b for r,g,b in image.getdata()))
                    self.assertGreater(len(image.getcolors(maxcolors=size*size)),16)
            self.assertIn('bookee_icon_foreground_glass21',(root/'res/mipmap-anydpi-v26/ic_launcher_glass21.xml').read_text())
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
