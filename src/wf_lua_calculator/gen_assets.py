# Renders the calculator's text as PNGs into app/lua: key labels, display and
# expression glyphs, clock digits. Lua text fonts are not on every device (the
# Redmi Watch 4 draws every label blank), images are. Same font as before: MiSans.
# Also writes glyph widths into main.lua (between the GLYPHS markers).
# Run: python gen_assets.py
import re
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).parent
OUT = HERE / "app" / "lua"
FONT = HERE.parent.parent / "fonts" / "MiSans-Demibold.woff2"
SS = 4
WHITE, GREY, ACCENT = (255, 255, 255), (142, 142, 147), (255, 159, 10)

for old in OUT.glob("*.png"):
    old.unlink()


def glyph(c, size, color):
    """One character, full line height (top = where a label's top would be), advance wide."""
    f = ImageFont.truetype(str(FONT), size * SS)
    asc, desc = f.getmetrics()
    adv = f.getlength(c)
    g = Image.new("L", (max(SS, round(adv)), asc + desc), 0)
    ImageDraw.Draw(g).text((0, asc), c, font=f, fill=255, anchor="ls")
    g = g.resize((max(1, round(adv / SS)), round((asc + desc) / SS)), Image.LANCZOS)
    img = Image.new("RGBA", g.size, color + (0,))
    img.putalpha(g)
    return img


def word(s, size, color):
    f = ImageFont.truetype(str(FONT), size * SS)
    x0, y0, x1, y1 = f.getbbox(s)
    g = Image.new("L", (x1 - x0 + 2 * SS, y1 - y0 + 2 * SS), 0)
    ImageDraw.Draw(g).text((SS - x0, SS - y0), s, font=f, fill=255)
    g = g.resize((g.width // SS, g.height // SS), Image.LANCZOS)
    img = Image.new("RGBA", g.size, color + (0,))
    img.putalpha(g)
    return img


# glyph sets: name -> size, colour, chars. ASCII "/" and "x" draw as ÷ and ×.
DRAW = {"/": "÷", "x": "×"}
SETS = {
    "d60": (60, WHITE, "0123456789,.-+eEro"),
    "d50": (50, WHITE, "0123456789,.-+eEro"),
    "d42": (42, WHITE, "0123456789,.-+eEro"),
    "d34": (34, WHITE, "0123456789,.-+eEro"),
    "x": (22, GREY, "0123456789,.-+e/x= "),  # expression line
    "t": (20, GREY, "0123456789:"),  # clock
}
widths = {}
for name, (size, col, chars) in SETS.items():
    widths[name] = {}
    for c in chars:
        g = glyph(DRAW.get(c, c), size, col)
        if c != " ":
            g.save(OUT / f"{name}{ord(c)}.png")
        widths[name][c] = g.width

# key labels: k_<id>.png white, operators also k_<id>_on.png in accent (selected key is white)
LABELS = {"AC": "AC", "C": "C", "bs": "<", "pct": "%", "pm": "±", ".": ".", "=": "=",
          "/": "÷", "x": "×", "-": "-", "+": "+"}
LABELS.update({d: d for d in "0123456789"})
for k, s in LABELS.items():
    op = k in "/x-+" and len(k) == 1
    size = 34 if op or k == "=" else 26 if k in ("AC", "C", "pm") else 32  # sizes the old labels used
    fid = {".": "dot", "=": "eq", "/": "div", "x": "mul", "-": "sub", "+": "add"}.get(k, k)
    word(s, size, WHITE).save(OUT / f"k_{fid}.png")
    if op:
        word(s, size, ACCENT).save(OUT / f"k_{fid}_on.png")

# widths into main.lua
def lua_key(c):
    return '["' + c.replace("\\", "\\\\").replace('"', '\\"') + '"]'


lines = ["local GW = {"]
for name, ws in widths.items():
    lines.append(f"    {name} = {{ " + ", ".join(f"{lua_key(c)} = {w}" for c, w in ws.items()) + " },")
lines.append("}")
main = OUT / "main.lua"
src = main.read_text(encoding="utf-8")
src = re.sub(r"(-- GLYPHS \(written by gen_assets.py\)\n).*?(-- /GLYPHS)", lambda m: m[1] + "\n".join(lines) + "\n" + m[2],
             src, flags=re.S)
main.write_text(src, encoding="utf-8", newline="\n")
print("assets written")
