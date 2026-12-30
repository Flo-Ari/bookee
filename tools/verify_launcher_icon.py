#!/usr/bin/env python3
"""Fail publication if APK launcher rasters do not match the current artwork."""
import io
import sys
import tempfile
import zipfile
from pathlib import Path
from PIL import Image
from brand_icon import render

def verify(apk):
    samples={}
    with tempfile.TemporaryDirectory() as temp:
        for size,adaptive in [(48,False),(72,False),(96,False),(144,False),(192,False),(432,True)]:
            file=Path(temp)/f'{size}.png'
            render(file,size,adaptive,foreground_only=adaptive)
            with Image.open(file) as image:
                samples[size]=image.convert('RGBA').tobytes()
    found=set()
    with zipfile.ZipFile(apk) as z:
        for name in z.namelist():
            if not name.startswith('res/') or not name.endswith('.png'):
                continue
            with Image.open(io.BytesIO(z.read(name))) as image:
                size=image.width
                if size in samples and image.height==size and image.convert('RGBA').tobytes()==samples[size]:
                    found.add(size)
    if found!=set(samples):
        raise ValueError(f'APK does not contain current icon rasters: missing {sorted(set(samples)-found)}')
    print('Verified new launcher icon pixels at',sorted(found))

if __name__=='__main__':
    verify(Path(sys.argv[1]))
