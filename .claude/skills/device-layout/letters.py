#!/usr/bin/env python3
"""Turns text into SVG outlines that fill a measured width, so printed lettering looks the same on every Mac.

    letters.py "SOME TEXT" LEFT RIGHT BASELINE CAP_HEIGHT [WEIGHT]

Prints the `d` of a <path>. Use any unit, as long as all four numbers share it. WEIGHT is how thick a stroke is,
as a percentage of the height of a capital: about 12 for fine print, 19 for keycaps.

Needs shapely. Install it in a virtual environment, not for the whole Mac:

    python3 -m venv build/venv && build/venv/bin/pip install shapely

The letters were drawn by hand after photos of one keyboard. For a device with other lettering, change the table:
a capital is 100 high, y runs down from the baseline, and each entry has the middle of the strokes, the heights to cut
them off at, and the space to leave at the left and right.
"""
import math
import re
import sys

from shapely.affinity import affine_transform, translate
from shapely.geometry import LineString, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import unary_union


def curves(d):
    out=[];p=(0,0)
    for c,a in re.findall(r'([MLHVCZ])([^MLHVCZ]*)',d):
        v=[float(t) for t in re.findall(r'-?\d*\.?\d+',a)]
        if c=='M': out.append([(v[0],v[1])]); v=v[2:]; c='L'
        if c=='Z': out[-1].append(out[-1][0])
        elif c=='H':
            for t in v: out[-1].append((t,out[-1][-1][1]))
        elif c=='V':
            for t in v: out[-1].append((out[-1][-1][0],t))
        elif c=='L':
            for i in range(0,len(v),2): out[-1].append((v[i],v[i+1]))
        elif c=='C':
            for i in range(0,len(v),6):
                a0=out[-1][-1]; b,e,f=(v[i],v[i+1]),(v[i+2],v[i+3]),(v[i+4],v[i+5])
                for k in range(1,11):
                    t=k/10; u=1-t; out[-1].append(tuple(u**3*a0[j]+3*u*u*t*b[j]+3*u*t*t*e[j]+t**3*f[j] for j in (0,1)))
    return out


def flip(d,W):  # Mirrors left and right.
    return re.sub(r'([MLHVCZ])([^MLHVCZ]*)',lambda m:m[1]+' '.join(str(W-float(t)) if m[1]=='H' or (m[1]!='V' and i%2==0) else t for i,t in enumerate(re.findall(r'-?\d*\.?\d+',m[2]))),d)


O='M39 -90.5C60 -90.5 68.5 -78 68.5 -50C68.5 -22 60 -9.5 39 -9.5C18 -9.5 9.5 -22 9.5 -50C9.5 -78 18 -90.5 39 -90.5Z'
S='M61 -89.5C52 -90.5 42 -90.5 34 -90.5C18 -90.5 9.5 -85 9.5 -72C9.5 -59 17 -55.5 34 -51C51 -46.5 58.5 -43 58.5 -29C58.5 -14 50 -9.5 33 -9.5C24 -9.5 13 -9.5 4 -10.5'
I='M9.5 0V-100'; BB='M9.5 -62C18 -66 26 -68.5 34 -68.5C50 -68.5 56.5 -60 56.5 -39C56.5 -17 49 -9.5 32 -9.5C23 -9.5 16 -10 9.5 -11'
NB='M9.5 -60C19 -65 27 -68.5 35 -68.5C49 -68.5 52.5 -61 52.5 -45V0'; PB='M34 -51'
C=(-100,0); X=(-78,0); N=(-999,999)
star=''.join('M25 -50L%.1f %.1f'%(25+25*math.cos(math.radians(a)),-50+25*math.sin(math.radians(a))) for a in (0,72,144,216,288))
br='M36 -94H30C21 -94 19 -88 19 -80V-66C19 -56 14 -50 4 -50M4 -49C14 -49 19 -43 19 -33V-19C19 -11 21 -5 30 -5H36'
# strokes, what to cut them to, space left and right
G={
'A':('M9 6L33 -106M68 6L44 -106M18 -29H59',C),'B':(I+'M9.5 -90.5H38C54 -90.5 61 -85 61 -73C61 -58 53 -53 38 -53H9.5M38 -53C56 -53 64.5 -47 64.5 -32C64.5 -15 56 -9.5 38 -9.5H9.5',C),
'C':('M66 -90C58 -90.5 50 -90.5 43 -90.5C18 -90.5 9.5 -80 9.5 -50C9.5 -20 18 -9.5 43 -9.5C50 -9.5 58 -9.5 66 -10',C),'D':(I+'M9.5 -90.5H33C58 -90.5 66.5 -78 66.5 -50C66.5 -22 58 -9.5 33 -9.5H9.5',C),
'E':(I+'M9.5 -90.5H63M9.5 -50.5H57M9.5 -9.5H63',C),'F':(I+'M9.5 -90.5H65M9.5 -44H57',C,7,4),
'G':('M69 -90C60 -90.5 51 -90.5 43 -90.5C18 -90.5 9.5 -80 9.5 -50C9.5 -20 18 -9.5 43 -9.5C52 -9.5 60 -10.5 64.5 -12V-54M42 -47H74',(-100,-1)),
'H':(I+'M70.5 0V-100M9.5 -50.5H70.5',C),'I':(I,C),'J':('M26 -100V-24C26 -10 19 -3 4 2',N),'K':(I+'M58 -106L31 -50L64 6M9.5 -50H34',C),'L':(I+'M9.5 -9.5H60',C),
'M':(I+'M89.5 0V-100M14 -106L49.5 -38L85 -106',C,7,7),'N':(I+'M67.5 0V-100M11 -106L66 6',C),'O':(O,C),'P':(I+'M9.5 -90.5H38C57 -90.5 63.5 -82 63.5 -63C63.5 -43 56 -35 38 -35H9.5',C),
'Q':(O+'M42 -12C46 4 54 9 72 8',N),'R':(I+'M9.5 -90.5H38C56 -90.5 62.5 -82 62.5 -64C62.5 -46 56 -38 38 -38H9.5M37 -42L64 6',C),'S':(S,C),'T':('M0 -90.5H67M33.5 -100V0',C),
'U':('M9.5 -100V-36C9.5 -17 17 -9.5 37 -9.5C57 -9.5 64.5 -17 64.5 -36V-100',C),'V':('M8 -106L36 6M71 -106L43 6',C),'W':('M8.5 -106L30 6M58 -106L35 6M63 -106L86 6M112.5 -106L91 6',C),
'X':('M9 -106L63 6M63 -106L9 6',C),'Y':('M8 -106L34.5 -44M61 -106L34.5 -44M34.5 -52V0',C),'Z':('M3 -90.5H66M1 -9.5H67M58 -96L9 -4',C),
'0':('M38 -90.5C59 -90.5 66.5 -78 66.5 -50C66.5 -22 59 -9.5 38 -9.5C17 -9.5 9.5 -22 9.5 -50C9.5 -78 17 -90.5 38 -90.5Z',C),'1':('M38.5 0V-100M3 -74L42 -98',C,5,8),
'2':('M4 -89.5C14 -90.5 22 -90.5 31 -90.5C48 -90.5 54.5 -84 54.5 -69C54.5 -56 50 -49 38 -36L11 -8M1 -9.5H64',C),
'3':('M4 -89.5C14 -90.5 22 -90.5 31 -90.5C49 -90.5 55.5 -85 55.5 -72C55.5 -57 48 -52.5 32 -52.5H14M32 -52.5C50 -52.5 57 -46 57 -31C57 -14 49 -9.5 30 -9.5C21 -9.5 12 -9.5 3 -10.5',C),
'4':('M40 -106L11 -24M2 -24.5H74M55 -52V0',C),'5':('M14.5 -100V-45M14.5 -90.5H62M14 -56C22 -60 29 -61 36 -61C52 -61 58.5 -53 58.5 -36C58.5 -16 50 -9.5 31 -9.5C22 -9.5 12 -9.5 3 -10.5',C),
'6':('M65 -89.5C57 -90.5 50 -90.5 44 -90.5C18 -90.5 9.5 -76 9.5 -46C9.5 -20 17 -9.5 37 -9.5C56 -9.5 64.5 -18 64.5 -35C64.5 -53 57 -60.5 39 -60.5C28 -60.5 19 -58 10 -54',C),'7':('M1 -90.5H66.5M56.5 -96L25 6',C),
'8':('M37 -53.5C22 -53.5 12 -60 12 -72C12 -85 21 -90.5 37 -90.5C53 -90.5 62 -85 62 -72C62 -60 52 -53.5 37 -53.5ZM37 -53.5C18 -53.5 9.5 -45 9.5 -31C9.5 -16 19 -9.5 37 -9.5C55 -9.5 64.5 -16 64.5 -31C64.5 -45 56 -53.5 37 -53.5Z',C),
'9':('M5 -10.5C14 -9.5 20 -9.5 27 -9.5C55 -9.5 63.5 -26 63.5 -56C63.5 -80 56 -90.5 36 -90.5C17 -90.5 9.5 -81 9.5 -65C9.5 -47 17 -39.5 35 -39.5C45 -39.5 54 -41 63 -44',C),
'a':([('M6 -68C16 -68.5 22 -68.5 32 -68.5C47 -68.5 52.5 -62 52.5 -48V0',19),('M52.5 -39H29C15 -39 8.5 -35 8.5 -24.5C8.5 -13 15 -8.5 27 -8.5C37 -8.5 45 -10 52.5 -13',16)],X,5,5),
'b':('M9.5 0V-107'+BB,N,7,5),'c':('M54 -68C48 -68.5 41 -68.5 36 -68.5C16 -68.5 9.5 -60 9.5 -39C9.5 -18 16 -9.5 36 -9.5C41 -9.5 48 -9.5 54 -10',X,5,4),'d':(flip('M9.5 0V-107'+BB,66),N,5,7),
'e':([('M55 -10C46 -9.5 40 -9.5 35 -9.5C16 -9.5 9.5 -18 9.5 -39C9.5 -60 16 -68.5 32 -68.5C47 -68.5 51.5 -61 51 -36',19),('M12 -36H59.5',15)],X,5,5),
'f':('M18 0V-76C18 -91 24 -97.5 37 -97.5C41 -97.5 43 -97.5 46 -97.2M0 -68.5H44',N,5,5),
'g':([('M28 -68C42 -68 48 -61 48 -50C48 -38 42 -31 28 -31C14 -31 8 -38 8 -50C8 -61 14 -68 28 -68Z',16),('M28 -70H61',16),('M13 -34C6 -27 6 -18 14 -9',15),('M31 -5C46 -5 53 -1 53 9.5C53 20 46 24 31 24C15 24 8 20 8 9.5C8 -1 15 -5 31 -5Z',16)],N,5,4),
'h':('M9.5 0V-107'+NB,N,7,7),'i':('M9.5 0V-77M9.5 -87V-107',N,7,7),'k':('M9.5 0V-107M52 -80L28 -40L57 6M9.5 -40H31',(-107,0),7,3),'l':('M9.5 0V-107',N,7,7),
'm':('M9.5 0V-78M9.5 -61C17 -66 24 -68.5 31 -68.5C44 -68.5 51 -63 51 -45V0M50 -60C59 -66 66 -68.5 73 -68.5C87 -68.5 92.5 -61 92.5 -45V0',X,7,7),'n':('M9.5 0V-78'+NB,X,7,7),
'o':('M31 -68.5C47 -68.5 52.5 -60 52.5 -39C52.5 -18 47 -9.5 31 -9.5C15 -9.5 9.5 -18 9.5 -39C9.5 -60 15 -68.5 31 -68.5Z',X),'p':('M9.5 26V-78'+BB,N,7,5),'r':('M9.5 0V-78M9.5 -58C18 -64 27 -68.5 42 -68.5',X,7,3),
's':('M51 -67.8C42 -68.5 35 -68.5 28 -68.5C15 -68.5 9.5 -64 9.5 -55.5C9.5 -46 15 -43.5 28 -40.5C42 -37.5 47.5 -34 47.5 -24C47.5 -13 41 -9.5 27 -9.5C19 -9.5 11 -9.5 4 -10.3',X,5,6),
't':('M17 -97V-26C17 -14 22 -9.5 32 -9.5C37 -9.5 41 -9.5 45 -9.8M0 -68.5H44',N,5,5),'u':('M9.5 -78V-32C9.5 -15 14 -9.5 28 -9.5C36 -9.5 44 -13 52.5 -18M52.5 -78V0',X,7,7),
'`':([('M3 -74L44 -61',15)],N),'~':([('M3 -32C12 -50 22 -52 34 -42C46 -32 55 -33 64 -50',16)],N),'!':('M9.5 -100V-31M9.5 -20V0',N),
'@':([('M75 -73V-32C75 -22 79 -18 85 -18C93 -18 96 -27 96 -48C96 -82 84 -95 53 -95C19 -95 8 -80 8 -50C8 -12 22 -3 53 -3C63 -3 72 -3.5 82 -5M72 -63C66 -65.5 61 -66 56 -66C41 -66 35 -59 35 -42C35 -25 41 -18 53 -18C62 -18 69 -22 75 -27',14)],N),
'#':([('M24 -94L18 -4M54 -94L48 -4M2 -66H72M0 -32H70',14)],N),'$':([(S,17),('M33 -108V-86M33 -14V8',15)],N),
'%':([('M23 -93C33 -93 38 -88 38 -75C38 -62 33 -57 23 -57C13 -57 8 -62 8 -75C8 -88 13 -93 23 -93ZM80 -43C90 -43 95 -38 95 -25C95 -12 90 -7 80 -7C70 -7 65 -12 65 -25C65 -38 70 -43 80 -43ZM74 -106L29 6',14)],C),
'^':([('M5 -46L29 -92L53 -46',16)],(-98,-50)),'&':([('M82 4L20 -62C8 -76 14 -91.5 34 -91.5C54 -91.5 58 -74 44 -63L22 -49C6 -38 8 -8 36 -8C58 -8 70 -22 72 -50',16)],C),
'*':([(star,13)],N),'(':([('M21 -103C4 -78 4 -25 21 0',16)],N),')':([('M4 -103C21 -78 21 -25 4 0',16)],N),
'-':('M0 -38H61',N),'_':('M0 -9.5H103',N),'=':([('M0 -52H69M0 -19H69',17)],N),'+':('M0 -36H69M34.5 -70.5V-1.5',N),
'[':([('M8.5 -102V3M0 -94H31M0 -5H31',17)],N),']':([('M22.5 -102V3M0 -94H31M0 -5H31',17)],N),'{':([(br,16)],N),'}':([(flip(br,40),16)],N),
'\\':([('M9 -106L46 6',17)],(-99,-1)),'|':([('M9 -100V0',17)],N),'/':([('M45 -106L8 6',17)],C),
';':([('M10 -93V-71',21),('M13 -49L7 -9',18)],N),':':([('M10 -93V-71M10 -50V-28',21)],N),"'":([('M10 -93V-58',20)],N),'"':([('M10 -93V-58M40 -93V-58',20)],N),
',':([('M13 -42L6 -2',18)],N),'.':([('M10 -31V-9',22)],N),'<':([('M49 -78L10 -48.5L49 -19',17)],N),'>':([('M0 -78L39 -48.5L0 -19',17)],N),
'?':([('M3 -92.5C12 -93.5 19 -93.5 26 -93.5C41 -93.5 46.5 -87 46.5 -75C46.5 -64 42 -59 34 -52C27 -46 25 -42 25 -31',18),('M25 -18V3',21)],N)}
# Fine print differs from the keycaps in these.
LABEL = {}
LABEL.update({
'v':('M6 -84L27.5 6M50 -84L28.5 6',X,2,2),'w':('M6 -84L23 6M42 -84L26 6M46 -84L62 6M82 -84L65 6',X,2,2),
'y':('M6 -84L30 2M54 -84L24 27',(-78,24),2,2),'.':([('M8 -14V0',19)],N,5,5),',':([('M9 -14L4 16',17)],N,5,5),':':([('M8 -66V-52M8 -14V0',19)],N,5,5),';':([('M10 -66V-52',19),('M11 -14L6 16',17)],N,5,5),
'-':('M0 -40H40',N),'[':([('M8.5 -110V14M0 -101.5H30M0 5.5H30',17)],N),']':([('M21.5 -110V14M0 -101.5H30M0 5.5H30',17)],N),'(':([('M21 -110C3 -80 3 -16 21 12',16)],N),')':([('M4 -110C22 -80 22 -16 4 12',16)],N),
'z':('M4 -68.5H50M3 -9.5H52M45 -74L9 -4',X,4,4)})
for c in 'AVWYTKL':
    LABEL[c] = (G[c][0], G[c][1], 7 if c in 'KL' else -1, -1)



def glyph(c, weight):
    """A letter's outline from x 0, its width, and the space it wants on both sides."""
    table = LABEL if weight < 18 and c in LABEL else G
    if c not in table and c not in LABEL: sys.exit(f"There is no letter {c!r} yet. Add it to the table.")
    entry = table[c] if c in table else LABEL[c]
    strokes = entry[0] if isinstance(entry[0], list) else [(entry[0], 19)]
    cut = entry[1] if len(entry) > 1 else N
    scale = (100 - weight) / 81 if cut != N else 1  # Thin strokes sit further out, so the letter stays as large.
    parts = []
    for path, usual in strokes:
        width = usual * weight / 19
        for points in curves(path):
            points = [(x * scale, -50 + (y + 50) * scale) for x, y in points]
            if points[0] == points[-1] and len(points) > 3:
                shape = Polygon(points)
                parts.append(shape.buffer(width / 2).difference(shape.buffer(-width / 2)))
            else:
                parts.append(LineString(points).buffer(width / 2, cap_style="flat", join_style="mitre", mitre_limit=6))
    shape = unary_union(parts).intersection(box(-999, cut[0], 999, cut[1])).buffer(-weight / 6).buffer(weight / 6, quad_segs=4).simplify(.3)
    left, _, right, _ = shape.bounds
    return (translate(shape, -left, 0), right - left, *(entry[2:] or (5, 5)))


def outline(shape, digits=2):
    number = lambda v: (f"{v:.{digits}f}".rstrip("0").rstrip(".") if digits else f"{v:.0f}") or "0"
    path = ""
    for part in getattr(shape, "geoms", [shape]):
        part = orient(part)
        for ring in (part.exterior, *part.interiors):
            path += "M" + "L".join(f"{number(x)} {number(y)}" for x, y in list(ring.coords)[:-1]) + "Z"
    return path


def line(text, left, right, baseline, cap, weight=19, space=30):
    """Fits the spacing between letters first, and stretches them only for what is left."""
    k, at, previous, placed, gaps = cap / 100, 0, None, [], 0
    for c in text:
        if c == " ": at += space; continue
        shape, width, before, after = glyph(c, weight)
        if previous is not None: at += previous + before + 5; gaps += 1
        placed.append((shape, at, gaps)); at += width; previous = after
    extra = max(-6, min(10, ((right - left) / k - at) / gaps)) if gaps else 0
    stretch = (right - left) / ((at + extra * gaps) * k)
    if not .85 < stretch < 1.15: print(f"{text!r} had to be stretched to {stretch:.0%}. Check the measurements.", file=sys.stderr)
    return "".join(outline(affine_transform(shape, [k * stretch, 0, 0, k, left + (x + extra * n) * k * stretch, baseline])) for shape, x, n in placed)


if __name__ == "__main__":
    if len(sys.argv) not in (6, 7): sys.exit(__doc__)
    print(line(sys.argv[1], *map(float, sys.argv[2:])))
