#!/usr/bin/env python3
# /// script
# requires-python = ">=3.9"
# dependencies = ["pillow"]
# ///
"""Makes stand-in recordings, so the edit can be tried without a Mac: `standin.py <folder>`, then
`edit.py <folder>`. They're gray boxes marked STAND-IN on every frame. They don't show the app, so never post them."""
import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONTS = Path(__file__).resolve().parent.parent.parent / "Daily" / "Resources" / "Fonts"
W, H, FPS = 660, 1434, 30  # half the 6.9 inch size

# Beats as FilmTests.swift names them, at about the time each should come, with where it taps.
CLIPS = {
    "today": [("start", .8), ("timeline", 3), ("evening", 7), ("end", 10.6)],
    "log": [("start", .8), ("tab Add", 2, .5, .95), ("water", 3.9, .84, .24), ("close", 5.8, .9, .1),
            ("last", 9.4, .9, .62), ("perfect", 10.2), ("end", 14.4)],
    "food": [("start", .8), ("add", 2.2, .87, .74), ("cooked", 3.7, .6, .7), ("recipe", 5.6, .3, .58),
             ("save", 8.4, .78, .93), ("saved", 10), ("end", 12)],
    "groceries": [("start", .8), ("hold", 1.9, .3, .3), ("ingredients", 4.2, .4, .5), ("list", 6),
                  ("check", 6.8, .4, .55), ("check", 8, .4, .62), ("check", 9.2, .4, .7), ("away", 10.6, .3, .78),
                  ("kitchen", 12.2), ("end", 15.4)],
    "cook": [("start", .8), ("cook", 2.4, .5, .93), ("next", 4.8, .75, .92), ("timer", 6.8, .35, .4), ("end", 10.8)],
    "gym": [("start", .8), ("begin", 2.2, .5, .7), ("set", 4.8, .87, .4), ("rest", 7.6), ("set2", 8.4, .87, .46),
            ("progress", 10.6, .3, .32), ("end", 15)],
    "gymdone": [("start", .8), ("last", 2, .87, .5), ("finish", 4.6, .5, .8), ("summary", 6.4), ("end", 9)],
    "week": [("start", .8), ("recap", 3.4, .28, .6), ("recap food", 6.2, .5, .5), ("recap gym", 8.4, .5, .5), ("end", 12)],
}


def main():
    out = Path(sys.argv[1]).expanduser() / "clips"
    out.mkdir(parents=True, exist_ok=True)
    big, mid, small = [ImageFont.truetype(str(FONTS / "BricolageGrotesque-ExtraBold.ttf"), s) for s in (96, 44, 30)]
    for name, beats in CLIPS.items():
        length = beats[-1][1] + .4
        pipe = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (W, H),
                                 "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-pix_fmt", "yuv420p",
                                 str(out / (name + ".mp4"))], stdin=subprocess.PIPE)
        for i in range(int(length * FPS)):
            t = i / FPS
            now = [b for b in beats if b[1] <= t]
            image = Image.new("RGB", (W, H), "#EEF0F3")
            draw = ImageDraw.Draw(image)
            step = len(now)
            for row in range(6):
                y = 150 + row * 200
                draw.rounded_rectangle((30, y, W - 30, y + 176), 30, fill="#FFFFFF" if (row + step) % 3 else "#DDE1E7")
            draw.rectangle((0, H - 120, W, H), fill="#FFFFFF")
            for n in range(5):
                draw.ellipse((44 + n * 134, H - 92, 88 + n * 134, H - 48), fill="#C9CED6")
            draw.text((W / 2, 560), "STAND-IN", font=big, fill="#D23B3B", anchor="mm")
            draw.text((W / 2, 640), "not the app", font=mid, fill="#D23B3B", anchor="mm")
            draw.text((W / 2, 80), "%s  %.1f s" % (name, t), font=mid, fill="#15171C", anchor="mm")
            draw.text((W / 2, 740), "beat: " + (now[-1][0] if now else "-"), font=small, fill="#5B616E", anchor="mm")
            for b in now:
                if len(b) == 4 and t - b[1] < .35:
                    x, y = b[2] * W, b[3] * H
                    draw.ellipse((x - 34, y - 34, x + 34, y + 34), fill="#8A909C", outline="#FFFFFF", width=4)
            pipe.stdin.write(image.tobytes())
        pipe.stdin.close()
        pipe.wait()
        info = {"clip": name, "ok": True, "look": "classic", "standin": True,
                "beats": [dict(name=b[0], t=b[1], **({"x": b[2], "y": b[3]} if len(b) == 4 else {})) for b in beats]}
        (out / (name + ".json")).write_text(json.dumps(info, indent=1))
        print(name)


if __name__ == "__main__":
    main()
