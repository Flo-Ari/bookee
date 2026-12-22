import tempfile
import zipfile
import unittest
from pathlib import Path
from PIL import Image, ImageChops, ImageColor
from brand_icon import ARTWORK, BACKGROUND, MASTER, apply_android, apply_web, render
from verify_launcher_icon import verify

class BrandIconTest(unittest.TestCase):
    def test_platform_assets_use_matching_foreground_and_background(self):
        background=ImageColor.getrgb(BACKGROUND)
        self.assertEqual(background,(255,255,255))
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            apply_android(root/'res')
            apply_web(root/'web')
            with Image.open(MASTER) as master, Image.open(ARTWORK) as art:
                render(root/'master.png',art.width)
                with Image.open(root/'master.png') as generated:
                    self.assertIsNone(ImageChops.difference(master,generated).getbbox())
                self.assertEqual(master.getpixel((0,0)),background)
                self.assertEqual(master.getpixel((256,256)),art.getpixel((256,256))[:3])
                red,green,blue=master.getpixel((256,345))
                for actual,accent in zip((red,green,blue),(40,102,164)):
                    self.assertAlmostEqual(actual,accent,delta=8)
            for path,size in (
                ('res/mipmap-mdpi/ic_launcher_glass21.png',48),
                ('res/mipmap-xxxhdpi/ic_launcher_glass21_round.png',192),
                ('web/icons/Icon-512.png',512),
                ('web/icons/Icon-maskable-192.png',192),
                ('web/favicon.png',32)):
                with Image.open(root/path) as image:
                    self.assertEqual(image.size,(size,size))
                    self.assertEqual(image.mode,'RGB')
                    self.assertEqual(image.getpixel((0,0)),background)
                    self.assertGreater(len(image.getcolors(maxcolors=size*size)),16)
            with Image.open(root/'res/drawable-nodpi/bookee_icon_foreground_glass21.png') as image:
                self.assertEqual(image.size,(432,432))
                self.assertEqual(image.mode,'RGBA')
                self.assertEqual(image.getpixel((0,0))[3],0)
                self.assertEqual(image.getpixel((216,216))[3],255)
            for suffix in ('','_round'):
                adaptive=(root/f'res/mipmap-anydpi-v26/ic_launcher_glass21{suffix}.xml').read_text()
                self.assertIn('@drawable/bookee_icon_foreground_glass21',adaptive)
                self.assertIn('@color/bookee_icon_background_glass21',adaptive)
            self.assertIn(BACKGROUND,(root/'res/values/bookee_icon_colors.xml').read_text())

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
