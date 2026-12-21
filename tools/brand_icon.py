#!/usr/bin/env python3
"""Build every launcher asset from the single approved bookee artwork."""
from pathlib import Path
from PIL import Image

ROOT=Path(__file__).resolve().parents[1]
MASTER=ROOT/"branding/bookee-icon.png"
ARTWORK=ROOT/"branding/bookee-icon-foreground.png"
BACKGROUND="#60A5FA"
ICON_NAME="ic_launcher_glass21"
FOREGROUND="bookee_icon_foreground_glass21"

def render(path,size,adaptive=False,*,foreground_only=False):
    with Image.open(ARTWORK) as source:
        if source.width!=source.height:
            raise ValueError("bookee source icon must be square")
        # Keep artwork within the safe area of Android and web launcher masks.
        inner=round(size*.81) if adaptive else size
        margin=(size-inner)//2
        resized=source.convert("RGBA").resize((inner,inner),Image.Resampling.LANCZOS)
        image=Image.new("RGBA",(size,size),(0,0,0,0) if foreground_only else BACKGROUND)
        image.alpha_composite(resized,(margin,margin))
        if not foreground_only:
            image=image.convert("RGB")
        path.parent.mkdir(parents=True,exist_ok=True)
        image.save(path,format="PNG",optimize=True)

def apply_android(res):
    for density,size in (("mdpi",48),("hdpi",72),("xhdpi",96),("xxhdpi",144),("xxxhdpi",192)):
        render(res/f"mipmap-{density}/{ICON_NAME}.png",size)
        render(res/f"mipmap-{density}/{ICON_NAME}_round.png",size)
    render(res/f"drawable-nodpi/{FOREGROUND}.png",432,adaptive=True,foreground_only=True)
    colors=res/"values/bookee_icon_colors.xml"
    colors.parent.mkdir(parents=True,exist_ok=True)
    colors.write_text(f'<resources><color name="bookee_icon_background_glass21">{BACKGROUND}</color></resources>\n')
    folder=res/"mipmap-anydpi-v26"
    folder.mkdir(parents=True,exist_ok=True)
    xml=('<?xml version="1.0" encoding="utf-8"?>\n'
         '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
         '  <background android:drawable="@color/bookee_icon_background_glass21"/>\n'
         f'  <foreground android:drawable="@drawable/{FOREGROUND}"/>\n'
         '</adaptive-icon>\n')
    for name in (ICON_NAME,ICON_NAME+"_round"):
        (folder/f"{name}.xml").write_text(xml)

def apply_web(web):
    for name,size in (("Icon-192.png",192),("Icon-512.png",512),("Icon-maskable-192.png",192),("Icon-maskable-512.png",512)):
        render(web/"icons"/name,size,adaptive="maskable" in name)
    render(web/"favicon.png",32)

if __name__=="__main__":
    with Image.open(ARTWORK) as source:
        size=source.width
    render(MASTER,size)
    if (ROOT/"android").is_dir():
        apply_android(ROOT/"android/app/src/main/res")
    if (ROOT/"web").is_dir():
        apply_web(ROOT/"web")
