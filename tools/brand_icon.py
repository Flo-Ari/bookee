#!/usr/bin/env python3
"""Build every launcher asset from the single approved bookee artwork."""
from pathlib import Path
from PIL import Image, ImageOps

ROOT=Path(__file__).resolve().parents[1]
MASTER=ROOT/"branding/bookee-icon.png"
BACKGROUND="#297D70"
ICON_NAME="ic_launcher_glass20"
FOREGROUND="bookee_icon_foreground_glass20"

def render(path,size,adaptive=False):
    with Image.open(MASTER) as source:
        source=source.convert("RGB")
        if source.width!=source.height:
            raise ValueError("bookee source icon must be square")
        if adaptive:
            # Keep artwork within the adaptive launcher safe-area; the
            # opaque background extends beyond the system's visible mask.
            inner=round(size*.81)
            resized=source.resize((inner,inner),Image.Resampling.LANCZOS)
            margin=(size-inner)//2
            image=ImageOps.expand(resized,border=(margin,margin,size-inner-margin,size-inner-margin),fill=BACKGROUND)
        else:
            image=source.resize((size,size),Image.Resampling.LANCZOS)
        path.parent.mkdir(parents=True,exist_ok=True)
        image.save(path,format="PNG",optimize=True)

def apply_android(res):
    for density,size in (("mdpi",48),("hdpi",72),("xhdpi",96),("xxhdpi",144),("xxxhdpi",192)):
        render(res/f"mipmap-{density}/{ICON_NAME}.png",size)
        render(res/f"mipmap-{density}/{ICON_NAME}_round.png",size)
    render(res/f"drawable-nodpi/{FOREGROUND}.png",432,adaptive=True)
    colors=res/"values/bookee_icon_colors.xml"
    colors.parent.mkdir(parents=True,exist_ok=True)
    colors.write_text(f'<resources><color name="bookee_icon_background_glass20">{BACKGROUND}</color></resources>\n')
    folder=res/"mipmap-anydpi-v26"
    folder.mkdir(parents=True,exist_ok=True)
    xml=('<?xml version="1.0" encoding="utf-8"?>\n'
         '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
         '  <background android:drawable="@color/bookee_icon_background_glass20"/>\n'
         f'  <foreground android:drawable="@drawable/{FOREGROUND}"/>\n'
         '</adaptive-icon>\n')
    for name in (ICON_NAME,ICON_NAME+"_round"):
        (folder/f"{name}.xml").write_text(xml)

def apply_web(web):
    for name,size in (("Icon-192.png",192),("Icon-512.png",512),("Icon-maskable-192.png",192),("Icon-maskable-512.png",512)):
        render(web/"icons"/name,size,adaptive="maskable" in name)
    render(web/"favicon.png",32)

if __name__=="__main__":
    # The master is design artwork, never regenerated or overwritten.
    with Image.open(MASTER) as image:
        image.verify()
