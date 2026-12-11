import os, sys
out = sys.argv[1]
W = 1024
def svg(body, defs=""):
    return f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{W}" viewBox="0 0 {W} {W}"><defs>{defs}</defs>{body}</svg>\n'

def lg(id, c1, c2, x1=0, y1=0, x2=0, y2=1):
    return f'<linearGradient id="{id}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"><stop offset="0" stop-color="{c1}"/><stop offset="1" stop-color="{c2}"/></linearGradient>'

layers = {}

# Background (optional in Icon Composer)
layers["00-background"] = (
    '<rect width="1024" height="1024" fill="url(#bg)"/>',
    lg("bg", "#FFF6E5", "#FFE3B8"))

# Basket back: the inside of the basket visible above the front rim
layers["01-basket-back"] = (
    '<path d="M150 540 Q150 470 230 462 L794 462 Q874 470 874 540 Z" fill="url(#bb)"/>',
    lg("bb", "#7A4A22", "#9A6232"))

# Pasta box, tilted back-left
layers["02-pasta-box"] = (
    '<g transform="rotate(-12 330 420)">'
    '<rect x="240" y="250" width="180" height="330" rx="22" fill="url(#box)"/>'
    '<rect x="262" y="330" width="136" height="110" rx="55" fill="#FFFFFF" opacity="0.92"/>'
    '<rect x="295" y="372" width="70" height="12" rx="6" fill="#2F7FD0"/>'
    '<rect x="305" y="394" width="50" height="10" rx="5" fill="#2F7FD0" opacity="0.6"/>'
    '</g>',
    lg("box", "#4FA8F5", "#2F7FD0"))

# Spice jar, right side
layers["03-spice-jar"] = (
    '<rect x="652" y="320" width="150" height="230" rx="34" fill="url(#jar)"/>'
    '<rect x="664" y="270" width="126" height="70" rx="18" fill="url(#cap)"/>'
    '<rect x="678" y="390" width="98" height="78" rx="16" fill="#FFFDF5" opacity="0.95"/>'
    '<circle cx="727" cy="429" r="18" fill="#E0A300"/>',
    lg("jar", "#FFD54A", "#F2B200") + lg("cap", "#6B4CC2", "#4E36A0"))

# Carrots with leafy tops, center
def carrot(cx, top, angle, length=360, width=96):
    hw = width/2
    leaves = (
        f'<path d="M{cx} {top+8} C{cx-70} {top-60} {cx-78} {top-150} {cx-38} {top-178} C{cx-20} {top-120} {cx-6} {top-60} {cx} {top+8} Z" fill="url(#leafA)"/>'
        f'<path d="M{cx} {top+8} C{cx-14} {top-80} {cx-6} {top-170} {cx+18} {top-206} C{cx+40} {top-150} {cx+26} {top-70} {cx} {top+8} Z" fill="url(#leafB)"/>'
        f'<path d="M{cx} {top+8} C{cx+56} {top-50} {cx+92} {top-130} {cx+70} {top-170} C{cx+34} {top-130} {cx+14} {top-60} {cx} {top+8} Z" fill="url(#leafA)"/>'
    )
    body = (f'<path d="M{cx-hw} {top+24} Q{cx-hw} {top} {cx} {top} Q{cx+hw} {top} {cx+hw} {top+24} '
            f'L{cx+8} {top+length} Q{cx} {top+length+14} {cx-8} {top+length} Z" fill="url(#carrot)"/>'
            f'<path d="M{cx-30} {top+90} L{cx-6} {top+86}" stroke="#E25E00" stroke-width="8" stroke-linecap="round" opacity="0.55"/>'
            f'<path d="M{cx+8} {top+150} L{cx+28} {top+146}" stroke="#E25E00" stroke-width="8" stroke-linecap="round" opacity="0.55"/>')
    return f'<g transform="rotate({angle} {cx} {top+length/2})">{leaves}{body}</g>'

layers["04-carrots"] = (
    carrot(430, 300, -16) + carrot(525, 240, 2) + carrot(612, 320, 16, length=320, width=86),
    lg("carrot", "#FF9A2E", "#FF6A00") + lg("leafA", "#5FD86F", "#2FB24A") + lg("leafB", "#4CCB5D", "#249A3C"))

# Basket front: woven body and rim
bands = ""
for i, y in enumerate([600, 680, 760]):
    bands += f'<rect x="150" y="{y}" width="724" height="40" rx="20" fill="#E0A766" opacity="0.55"/>'
layers["05-basket-front"] = (
    '<clipPath id="bodyClip"><path d="M150 520 L874 520 L812 850 Q804 884 770 884 L254 884 Q220 884 212 850 Z"/></clipPath>'
    '<path d="M150 520 L874 520 L812 850 Q804 884 770 884 L254 884 Q220 884 212 850 Z" fill="url(#body)"/>'
    f'<g clip-path="url(#bodyClip)">{bands}</g>'
    '<rect x="120" y="488" width="784" height="76" rx="38" fill="url(#rim)"/>',
    lg("body", "#C98A4B", "#A8692F") + lg("rim", "#DDA060", "#B97938"))

os.makedirs(os.path.join(out, "layers"), exist_ok=True)
for name, (body, defs) in layers.items():
    open(os.path.join(out, "layers", name + ".svg"), "w").write(svg(body, defs))

# Flattened preview, all layers, clipped to an icon-like rounded square
allbody = "".join(b for b, d in layers.values())
alldefs = "".join(d for b, d in layers.values())
open(os.path.join(out, "preview.svg"), "w").write(svg(
    f'<clipPath id="squircle"><rect width="1024" height="1024" rx="228"/></clipPath><g clip-path="url(#squircle)">{allbody}</g>', alldefs))
open(os.path.join(out, "artwork-flat.svg"), "w").write(svg(allbody, alldefs))
