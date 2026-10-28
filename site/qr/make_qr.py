# Branded QR codes with the app icon in the middle: python3 site/qr/make_qr.py [url]  (needs: pip install segno pillow)
import segno, sys
from PIL import Image, ImageDraw
URL = sys.argv[1] if len(sys.argv) > 1 else "https://kgeee.github.io/daily/"
ROOT = __import__("os").path.dirname(__import__("os").path.abspath(__file__))
LOGO = ROOT + "/../../Daily/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
OUT = ROOT
qr = segno.make(URL, error='h', boost_error=False)
m = [list(r) for r in qr.matrix]
n = len(m)
S = 40                     # px per module
quiet = 4
size = (n + 2*quiet) * S
def render(theme):
    bg, fg = ((0x17,0x18,0x1C), (0xF3,0xF4,0xF6)) if theme=="dark" else ((0xFF,0xFF,0xFF), (0x15,0x17,0x1C))
    finder = [(0x8E,0x8C,0xF0), (0x4C,0x8D,0xF0), (0x3E,0xAE,0x74)]
    img = Image.new("RGB", (size, size), bg)
    d = ImageDraw.Draw(img)
    # center logo area (modules cleared)
    logo_mod = int(n * 0.24) | 1
    c0 = (n - logo_mod)//2; c1 = c0 + logo_mod
    def in_finder(r, c):
        return (r < 7 and c < 7) or (r < 7 and c >= n-7) or (r >= n-7 and c < 7)
    for r in range(n):
        for c in range(n):
            if not m[r][c] or in_finder(r, c): continue
            if c0-1 <= r <= c1 and c0-1 <= c <= c1: continue
            x = (c+quiet)*S; y = (r+quiet)*S
            pad = S*0.08
            d.rounded_rectangle([x+pad, y+pad, x+S-pad, y+S-pad], radius=S*0.42, fill=fg)
    for (r, c), col in zip([(0,0),(0,n-7),(n-7,0)], finder):
        x = (c+quiet)*S; y = (r+quiet)*S
        d.rounded_rectangle([x, y, x+7*S, y+7*S], radius=S*2.2, fill=col)
        d.rounded_rectangle([x+S, y+S, x+6*S, y+6*S], radius=S*1.5, fill=bg)
        d.rounded_rectangle([x+2*S, y+2*S, x+5*S, y+5*S], radius=S*1.0, fill=col)
    # logo
    lsize = int(logo_mod * S * 0.92)
    logo = Image.open(LOGO).convert("RGB").resize((lsize, lsize), Image.LANCZOS)
    mask = Image.new("L", (lsize, lsize), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0,0,lsize-1,lsize-1], radius=int(lsize*0.225), fill=255)
    off = (size - lsize)//2
    img.paste(logo, (off, off), mask)
    return img
for theme in ("dark", "light"):
    im = render(theme)
    im.save(f"{OUT}/daily-qr-{theme}.png")
print(n, size, qr.version, qr.error)
