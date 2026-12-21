#!/usr/bin/env python3
"""Original monochrome glass ledger artwork (not a system icon replica)."""
from PIL import Image, ImageDraw, ImageFilter
from pathlib import Path
import math

def draw(output):
    n=1024
    image=Image.new('RGB',(n,n))
    pixels=image.load()
    for y in range(n):
        for x in range(n):
            distance=math.hypot((x-250)/900,(y-80)/1000)
            value=int(47+106*max(0,1-distance)+16*y/n)
            pixels[x,y]=(value,value,value)
    image=image.convert('RGBA')
    # Soft shadow beneath a floating translucent book.
    shadow=Image.new('RGBA',(n,n));d=ImageDraw.Draw(shadow)
    d.rounded_rectangle((270,228,784,851),radius=107,fill=(0,0,0,130))
    image.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(32)))
    mask=Image.new('L',(n,n));d=ImageDraw.Draw(mask)
    d.rounded_rectangle((240,190,756,814),radius=96,fill=255)
    glass=Image.new('RGBA',(n,n));p=glass.load()
    for y in range(190,815):
        for x in range(240,757):
            q=(y-190)/625; u=(x-240)/516
            shine=math.exp(-((u+q-.39)/.29)**2)
            v=int(165+72*(1-q)+14*shine)
            v=min(255,v)
            p[x,y]=(v,v,v,215+int(25*shine))
    glass.putalpha(mask.point(lambda a:int(a*.89)))
    image.alpha_composite(glass)
    d=ImageDraw.Draw(image)
    d.rounded_rectangle((242,192,754,812),radius=94,outline=(232,232,232),width=5)
    d.rounded_rectangle((254,204,742,800),radius=82,outline=(165,165,165),width=3)
    # Slim binding and three page edges, leaving the currency glyph uncluttered.
    d.line((308,218,308,785),fill=(119,119,119),width=4)
    d.line((319,222,319,780),fill=(232,232,232),width=3)
    # Clean original angular yuan strokes, in dark graphite for legibility.
    ink=(50,50,50)
    def stroke(points,width=32):
        d.line(points,fill=ink,width=width,joint='curve')
        radius=width//2
        for x,y in (points[0],points[-1]):
            d.ellipse((x-radius,y-radius,x+radius,y+radius),fill=ink)
    stroke([(425,350),(535,484),(645,350)])
    stroke([(535,484),(535,664)])
    stroke([(439,505),(631,505)],27)
    stroke([(439,571),(631,571)],27)
    output.parent.mkdir(parents=True,exist_ok=True)
    image.convert('RGB').save(output,optimize=True)

if __name__=='__main__':
    draw(Path(__file__).resolve().parents[1]/'branding/bookee-icon.png')
