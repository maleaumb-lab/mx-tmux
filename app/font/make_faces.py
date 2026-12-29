"""Builds MultitaskTmuxFaces.ttf: the mascot with 21 faces, three characters each, from U+10CA50 on in the order of F
(face n = 0x10CA50 + 3n, n from 0), and
MultitaskTmuxSmall.ttf: the same at three quarters of the size, from U+10CAA0 on, for the boards bar. mt.zsh (MT_ANIM) plays some of them. Made like make_font.py; needs fontTools."""
import os
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
def both(*r): return [*r,*[(32-x-w,y,w,h) for x,y,w,h in r]]
E=(8,4,2,4)
LEFT,RIGHT=[(6,4,2,4),(18,4,2,4)],[(12,4,2,4),(24,4,2,4)]
WH=[(6,4,2,4),(18,4,2,4),(11,10,4,4)]
F=[("normal",both(E)),("blink",both((7,6,4,2))),("wink",[E,(21,6,4,2)]),("happy",both((7,6,2,2),(9,4,2,2),(11,6,2,2))),
("smile",both(E,(12,9,2,2))+[(14,11,4,2)]),("sad",both(E,(12,11,2,2))+[(14,9,4,2)]),("surprised",both((7,3,4,5))+[(14,10,4,4)]),
("talking",both(E)+[(12,9,8,4)]),("looks left",LEFT),("looks right",RIGHT),
("angry",both((7,2,2,2),(9,4,2,4),(11,6,1,2))),("dizzy",both((7,3,2,2),(11,3,2,2),(9,5,2,2),(7,7,2,2),(11,7,2,2))),
("squeezed",both((7,3,2,2),(9,5,2,2),(7,7,2,2))),("cool",both((6,4,8,4))+[(14,4,4,2)]),("sleeping",[(6,11,4,2),(16,11,4,2)]),
("walk left 1",LEFT),("walk left 2",LEFT),("walk right 1",RIGHT),("walk right 2",RIGHT),("whistle 1",WH),("whistle 2",WH)]
C=618;OV=12
def body(x,y): 
    return (4<=x<28 and y<16) or (8<=y<12) or (y>=16 and x//2 in(3,5,10,12))
Z=["######","######","...##.","..##..",".##...","######","######"]
def asleep(x,y):  # lying down (no legs), a z over its head
    return (3<=x<23 and 6<=y<20) or (0<=x<26 and 13<=y<17) or (26<=x<32 and y<7 and Z[y][x-26]=="#")
def walk(step):  # two of the four legs are up, the other two take the step
    def on(x,y):
        if y<16: return body(x,y)
        up=(6,20) if step else (10,24); down=(10,24) if step else (6,20)
        return any(a<=x<a+2 for a in down) or (y<18 and any(a<=x<a+2 for a in up))
    return on
NOTE=[["..##.","..###","..#.#","..#..","###..","###.."],["...##","...##","...#.",".###.",".###."]]
def whistle(n):  # a little narrower: room for the note beside its head
    def on(x,y):
        g,x0,y0=NOTE[n],27,(3,0)[n]
        if x0<=x<x0+5 and y0<=y<y0+len(g): return g[y-y0][x-x0]=="#"
        return (2<=x<24 and y<16) or (0<=x<26 and 8<=y<12) or (y>=16 and x//2 in(2,4,8,10))
    return on
SHAPE={"sleeping":asleep,"walk left 1":walk(0),"walk left 2":walk(1),"walk right 1":walk(0),"walk right 2":walk(1),"whistle 1":whistle(0),"whistle 2":whistle(1)}
def build(name,first,k=1):  # k: size, 1 = the whole line
    PX,PY=3*C/32*k,56*k; X0,B=1.5*C*(1-k),355-560*k
    names=[".notdef"];cm={};gl={".notdef":TTGlyphPen(None).glyph()}
    for j,(n,holes) in enumerate(F):
        shape=SHAPE.get(n,body)
        on=lambda x,y: shape(x,y) and not any(a<=x<a+w and b<=y<b+h for a,b,w,h in holes)
        for p in range(3):
            pen=TTGlyphPen(None);L=p*C-(OV if p else 0);R=(p+1)*C+(OV if p<2 else 0)
            for y in range(20):
                x=0
                while x<32:
                    if not on(x,y): x+=1; continue
                    e=x
                    while e<32 and on(e,y): e+=1
                    a,b=max(X0+x*PX,L)-p*C,min(X0+e*PX,R)-p*C
                    if b>a:
                        t=B+(20-y)*PY; low=t-PY-(3 if y<19 and all(on(i,y+1) for i in range(x,e)) else 0)
                        q=[tuple(map(round,z)) for z in((a,low),(a,t),(b,t),(b,low))]
                        pen.moveTo(q[0]);[pen.lineTo(z) for z in q[1:]];pen.closePath()
                    x=e
            g=f"f{j}_{p}";names.append(g);cm[first+3*j+p]=g;gl[g]=pen.glyph()
    fb=FontBuilder(1000,isTTF=True);fb.setupGlyphOrder(names);fb.setupCharacterMap(cm);fb.setupGlyf(gl)
    fb.setupHorizontalMetrics({n:(C,getattr(gl[n],'xMin',0) or 0) for n in names});fb.setupHorizontalHeader(ascent=950,descent=-240)
    fb.setupNameTable(dict(familyName=f"MultitaskTmux {name}",styleName="Regular",uniqueFontIdentifier=f"MultitaskTmux{name} 1",fullName=f"MultitaskTmux {name}",version="Version 1.000",psName=f"MultitaskTmux{name}-Regular"))
    fb.setupOS2(sTypoAscender=950,sTypoDescender=-240,usWinAscent=950,usWinDescent=240,ulCodePageRange1=1);fb.setupPost(isFixedPitch=1)
    fb.save(os.path.join(os.path.dirname(os.path.abspath(__file__)),f"MultitaskTmux{name}.ttf"))
build("Faces",0x10CA50)
build("Small",0x10CAA0,.75)
