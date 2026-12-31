#!/usr/bin/env python3
# /// script
# requires-python = ">=3.9"
# dependencies = ["numpy", "opencv-python-headless", "pillow"]
# ///
"""Turns the recordings from video/film.py into finished videos.

    uv run video/edit/edit.py ~/Desktop/daily-film            (uv fetches the three Python packages)
    uv run video/edit/edit.py ~/Desktop/daily-film intro food (only these)

Makes, in <folder>/videos:
    <clip>.mp4        one short video per clip, 1080 x 1920
    intro.mp4         all of them in one 60 to 90 second video, 1080 x 1920
    app-preview.mp4   App Store preview, 886 x 1920, 15 to 30 seconds, app screens only
What they show is in cut.json. Needs ffmpeg. There is no music: every video has a silent track.
"""
import argparse
import json
import re
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = Path(__file__).resolve().parent
FONTS = HERE.parent.parent / "Daily" / "Resources" / "Fonts"
FPS = 30
W, H = 1080, 1920
# The app's screen on the social videos: whole, never cropped, below the title.
SCREEN_W, SCREEN_TOP, CORNER = 676, 404, 62
INK = (0x15, 0x17, 0x1C)
SLIDE = 0.42  # seconds between scenes


class Stop(Exception):
    pass


def ease(x):
    x = min(max(x, 0.0), 1.0)
    return 1 - (1 - x) ** 3


def smooth(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def rgb(code):
    return tuple(int(code[i:i + 2], 16) for i in (0, 2, 4))


def is_dark(color):
    return sum(color) < 380


# ---------- recordings ----------

class Clip:
    def __init__(self, folder, name):
        self.name = name
        self.video = folder / (name + ".mp4")
        info = json.loads((folder / (name + ".json")).read_text())
        self.look = info.get("look", "classic")
        self.is_standin = bool(info.get("standin"))
        self.beats = {}
        for beat in info["beats"]:
            self.beats.setdefault(beat["name"], beat["t"])
        # The first set, whatever this gym screen calls it.
        self.beats["GYM"] = self.beats.get("lift", self.beats.get("set", 0))
        probe = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height",
                                "-of", "csv=p=0", str(self.video)], stdout=subprocess.PIPE, text=True, check=True)
        self.width, self.height = [int(n) for n in probe.stdout.strip().split(",")[:2]]

    def time(self, text):
        """"recipe-0.5" -> seconds into the recording."""
        found = re.match(r"^(.*?)([+-]\d+(?:\.\d+)?)?$", text)
        name, extra = found.group(1), float(found.group(2) or 0)
        if name not in self.beats:
            raise Stop("%s has no beat called %s. It has: %s." % (self.name, name, ", ".join(self.beats)))
        return max(self.beats[name] + extra, 0)


def frames(clip, start, seconds, width):
    """The recording from `start`, at a steady 30 a second and `width` wide.

    Simulator recordings only hold a frame when the screen changes, so this reads from the beginning (a seek
    would skip the still parts) and keeps the last picture if the recording runs out.
    """
    height = int(round(clip.height * width / clip.width / 2)) * 2
    reader = subprocess.Popen(["ffmpeg", "-v", "error", "-i", str(clip.video), "-vf",
                               "fps=%d,scale=%d:%d:flags=area" % (FPS, width, height), "-t", "%.3f" % (start + seconds + 1),
                               "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL)  # it complains when we stop reading early
    size = width * height * 3
    last = None
    try:
        for index in range(int(round((start + seconds) * FPS))):
            data = reader.stdout.read(size) if reader else b""
            if len(data) == size:
                last = np.frombuffer(data, np.uint8).reshape(height, width, 3)
            if last is None:
                raise Stop("%s is empty." % clip.video)
            if index >= int(round(start * FPS)):
                yield last
    finally:
        reader.stdout.close()
        reader.terminate()
        reader.wait()


# ---------- drawing ----------

def font(size, name="BricolageGrotesque-ExtraBold.ttf"):
    return ImageFont.truetype(str(FONTS / name), size)


def text_lines(text, size, color, width=W, center=True, name="BricolageGrotesque-ExtraBold.ttf"):
    """Each line as its own picture with see-through edges, so they can move separately."""
    face = font(size, name)
    out = []
    for line in text.split("\n"):
        image = Image.new("RGBA", (width, int(size * 1.35)), color + (0,))
        draw = ImageDraw.Draw(image)
        length = draw.textlength(line, font=face)
        if length > width - 80:
            raise Stop("This title line is too long: %s" % line)
        draw.text(((width - length) / 2 if center else 0, size * 0.1), line, font=face, fill=color + (255,))
        out.append(np.asarray(image))
    return out


def blend(canvas, picture, x, y, alpha=1.0):
    """Draws an RGBA picture onto the canvas at a (possibly fractional) place."""
    ph, pw = picture.shape[:2]
    ix, iy = int(np.floor(x)), int(np.floor(y))
    fx, fy = x - ix, y - iy
    if fx or fy:
        picture = cv2.warpAffine(picture, np.float32([[1, 0, fx], [0, 1, fy]]), (pw + 1, ph + 1),
                                 borderMode=cv2.BORDER_CONSTANT, borderValue=tuple(int(c) for c in picture[0, 0, :3]) + (0,))
        ph, pw = picture.shape[:2]
    x0, y0, x1, y1 = max(ix, 0), max(iy, 0), min(ix + pw, canvas.shape[1]), min(iy + ph, canvas.shape[0])
    if x0 >= x1 or y0 >= y1:
        return
    part = picture[y0 - iy:y1 - iy, x0 - ix:x1 - ix]
    over = cv2.multiply(cv2.extractChannel(part, 3), alpha / 255.0, dtype=cv2.CV_32F)
    region = canvas[y0:y1, x0:x1]
    region[:] = cv2.blendLinear(cv2.cvtColor(part, cv2.COLOR_RGBA2RGB), region.copy(), over, 1 - over)


def sheet(old, new, k):
    """A plain background, `k` of the way from one color to the other."""
    canvas = np.empty((H, W, 3), np.uint8)
    cv2.rectangle(canvas, (0, 0), (W, H), [round(a + (b - a) * k) for a, b in zip(old, new)], -1)
    return canvas


class Card:
    """The rounded screen and its shadow."""

    def __init__(self, aspect):
        self.w = SCREEN_W
        self.h = int(round(SCREEN_W * aspect))
        scale = 4
        mask = Image.new("L", (self.w * scale, self.h * scale), 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, self.w * scale - 1, self.h * scale - 1), CORNER * scale, fill=255)
        self.mask = np.asarray(mask.resize((self.w, self.h), Image.LANCZOS))
        self.pad = 90
        shadow = Image.new("L", (self.w + 2 * self.pad, self.h + 2 * self.pad), 0)
        ImageDraw.Draw(shadow).rounded_rectangle((self.pad, self.pad + 18, self.pad + self.w, self.pad + self.h + 18),
                                                 CORNER, fill=58)
        shadow = np.asarray(shadow.filter(ImageFilter.GaussianBlur(34)))
        self.shadow = np.zeros(shadow.shape + (4,), np.uint8)
        self.shadow[:, :, :3] = INK
        self.shadow[:, :, 3] = shadow

    def draw(self, canvas, frame, x, y, zoom=1.0, cx=0.5, cy=0.5):
        fh, fw = frame.shape[:2]
        s = self.w / fw * zoom
        # Keep the picture's edges outside the card while zoomed.
        tx = min(max(self.w * (0.5 - cx * zoom), self.w * (1 - zoom)), 0)
        ty = min(max(self.h * (0.5 - cy * zoom), self.h * (1 - zoom)), 0)
        picture = cv2.warpAffine(frame, np.float32([[s, 0, tx], [0, self.h / fh * zoom, ty]]), (self.w, self.h),
                                 flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
        blend(canvas, self.shadow, x - self.pad, y - self.pad)
        blend(canvas, cv2.merge([*cv2.split(picture), self.mask]), x, y)


def draw_title(canvas, lines, t, leaving=0.0, top=146, step=102):
    for i, line in enumerate(lines):
        k = ease((t - 0.08 - i * 0.09) / 0.5)
        blend(canvas, line, 0, top + i * step + (1 - k) * 46 - leaving * 30, k * (1 - leaving))


class Movie:
    """Frames in, an H.264 file with a silent stereo track out."""

    def __init__(self, path, width, height, extra):
        self.path = path
        path.parent.mkdir(parents=True, exist_ok=True)
        self.count = 0
        self.pipe = subprocess.Popen(
            ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "%dx%d" % (width, height),
             "-r", str(FPS), "-i", "-", "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo", "-shortest",
             "-vf", "scale=out_color_matrix=bt709:out_range=tv", "-c:v", "libx264", "-pix_fmt", "yuv420p",
             "-profile:v", "high", "-level", "4.0", "-colorspace", "bt709", "-color_primaries", "bt709",
             "-color_trc", "bt709", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart"] + extra + [str(path)],
            stdin=subprocess.PIPE)

    def add(self, canvas):
        self.pipe.stdin.write(canvas.tobytes())
        self.count += 1

    def close(self):
        self.pipe.stdin.close()
        if self.pipe.wait() != 0:
            raise Stop("ffmpeg couldn't write %s." % self.path)
        return self.count / FPS


SOCIAL = ["-crf", "17", "-preset", "medium", "-maxrate", "14M", "-bufsize", "20M"]
# Apple asks for 10 to 12 Mbps. App screens are too still to reach that by themselves, so the rate is held.
PREVIEW = ["-b:v", "11M", "-minrate", "11M", "-maxrate", "11M", "-bufsize", "11M", "-preset", "slow",
           "-x264-params", "nal-hrd=cbr:force-cfr=1"]


# ---------- social videos ----------

class Scene:
    """One recording under one title. `cuts` are (clip, start, seconds) played back to back."""

    def __init__(self, cuts, title, color, zooms=()):
        self.cuts, self.color, self.zooms = cuts, color, zooms
        self.lines = text_lines(title, 84, (255, 255, 255) if is_dark(color) else INK)
        self.seconds = sum(c[2] for c in cuts)

    def pictures(self):
        for clip, start, seconds in self.cuts:
            for i, frame in enumerate(frames(clip, start, seconds, 860)):
                yield frame, start + i / FPS

    def camera(self, t):
        """How far in, and where, at `t` seconds of the recording."""
        zoom, cx, cy = 1.0, 0.5, 0.5
        for start, end, scale, x, y in self.zooms:
            k = smooth((t - start) / 0.7) * (1 - smooth((t - end) / 0.6))
            if k > 0:
                zoom, cx, cy = 1 + (scale - 1) * k, x, y
        return zoom, cx, cy


def app_icon(folder, size):
    """The filmed build's icon (film.py saves it), with the corners iOS gives it."""
    if not (folder / "icon.png").exists():
        return None
    image = Image.open(str(folder / "icon.png")).convert("RGB").resize((size, size), Image.LANCZOS)
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size * 4 - 1, size * 4 - 1), size * 4 * 0.225, fill=255)
    image.putalpha(mask.resize((size, size), Image.LANCZOS))
    return np.asarray(image)


def end_card(cut, seconds):
    color = rgb(cut["colors"]["end"])
    icon = cut["icon"]
    name = text_lines(cut["end_card"]["name"], 250, (255, 255, 255))[0]
    line = text_lines(cut["end_card"]["line"], 58, (0xB9, 0xBE, 0xC8), name="AtkinsonHyperlegible-Regular.ttf")[0]

    def draw(canvas, t):
        k, j = ease((t - 0.1) / 0.55), ease((t - 0.35) / 0.55)
        down = 0 if icon is None else 130
        if icon is not None:
            blend(canvas, icon, (W - icon.shape[1]) / 2, 520 + (1 - k) * 60, k)
        blend(canvas, name, 0, 730 + down + (1 - k) * 60, k)
        blend(canvas, line, 0, 1050 + down + (1 - j) * 40, j)
    return color, seconds, draw


def render(scenes, ending, path):
    """Scenes slide from one to the next while the background color changes. The first scene's screen is
    already there on frame one, because that frame is the cover on most apps."""
    movie = Movie(path, W, H, SOCIAL)
    card = Card(scenes[0].cuts[0][0].height / scenes[0].cuts[0][0].width)
    home = (W - card.w) / 2
    before = None  # the last picture and color of the scene before
    for number, scene in enumerate(scenes):
        t = 0.0
        for frame, at in scene.pictures():
            k = ease(t / SLIDE) if before else 1.0
            canvas = sheet(before[1] if before else scene.color, scene.color, smooth(t / SLIDE))
            if before and k < 0.999:
                card.draw(canvas, before[0], home - k * W, SCREEN_TOP, *before[2])
            view = scene.camera(at)
            card.draw(canvas, frame, home + (1 - k) * W, SCREEN_TOP, *view)
            draw_title(canvas, scene.lines, t + (1.0 if number == 0 else 0))
            movie.add(canvas)
            t += 1 / FPS
        before = (frame.copy(), scene.color, view)
    color, seconds, draw = ending
    for i in range(int(seconds * FPS)):
        t = i / FPS
        canvas = sheet(before[1], color, smooth(t / SLIDE))
        k = ease(t / SLIDE)
        if k < 0.999:
            card.draw(canvas, before[0], home, SCREEN_TOP + k * (H - SCREEN_TOP + 100), *before[2])
        draw(canvas, t)
        movie.add(canvas)
    return movie.close()


def title_for(cut, clip):
    title = cut["titles"][clip.name]
    return title if isinstance(title, str) else title[clip.look]


def zooms_for(cut, clip):
    return [(clip.time(a), clip.time(b), scale, x, y) for a, b, scale, x, y in cut["zooms"].get(clip.name, [])]


def make_scene(cut, clip, start, end):
    a, b = clip.time(start), clip.time(end)
    if b - a < 0.5:
        raise Stop("%s from %s to %s is only %.1f seconds long." % (clip.name, start, end, b - a))
    return Scene([(clip, a, b - a)], title_for(cut, clip), rgb(cut["colors"][clip.name]), zooms_for(cut, clip))


def make_short(cut, clip, out):
    return render([make_scene(cut, clip, "start+0.2", "end")], end_card(cut, 1.8), out / (clip.name + ".mp4"))


def make_intro(cut, clips, out):
    plan = cut["intro"]
    shots = [(clips[name], clips[name].time(at), seconds) for name, at, seconds in plan["open"]["shots"] if name in clips]
    scenes = [Scene(shots, plan["open"]["title"], rgb(cut["colors"]["open"]))] if shots else []
    scenes += [make_scene(cut, clips[name], a, b) for name, a, b in plan["scenes"] if name in clips]
    missing = [s[0] for s in plan["scenes"] if s[0] not in clips]
    if missing:
        print("  The intro leaves out %s: not recorded." % ", ".join(missing))
    seconds = render(scenes, end_card(cut, cut["end_card"]["seconds"]), out / "intro.mp4")
    check_length("intro.mp4", seconds, plan)
    return seconds


# ---------- App Store preview ----------

def caption(text):
    face = font(44, "BricolageGrotesque-Bold.ttf")
    length = int(ImageDraw.Draw(Image.new("L", (1, 1))).textlength(text, font=face))
    if length > 886 - 130:
        raise Stop("This App Store caption is too long: %s" % text)
    w, h = length + 84, 104
    image = Image.new("RGBA", (w * 4, h * 4), INK + (0,))
    ImageDraw.Draw(image).rounded_rectangle((0, 0, w * 4 - 1, h * 4 - 1), h * 2, fill=INK + (242,))
    image = image.resize((w, h), Image.LANCZOS)
    ImageDraw.Draw(image).text((42, 25), text, font=face, fill=(255, 255, 255, 255))
    return np.asarray(image)


def make_preview(cut, clips, out):
    """The recordings themselves, edge to edge, with a caption and plain fades: Apple allows nothing else."""
    width, height = 886, 1920
    plan = cut["app_preview"]
    missing = [s[0] for s in plan["scenes"] if s[0] not in clips]
    if missing:
        print("  The App Store preview leaves out %s: not recorded." % ", ".join(missing))
    movie = Movie(out / "app-preview.mp4", width, height, PREVIEW)
    before = None
    for name, a, b, text in plan["scenes"]:
        if name not in clips:
            continue
        clip = clips[name]
        start = clip.time(a)
        end = min(clip.time(b), clip.beats["end"])
        words = caption(text)
        for i, frame in enumerate(frames(clip, start, end - start, width)):
            t = i / FPS
            # 9:19.5 against the phone's own shape: a few lines come off the bottom.
            canvas = frame[:height].copy() if frame.shape[0] >= height else cv2.resize(frame, (width, height))
            if before is not None and t < 0.3:
                canvas = cv2.addWeighted(canvas, t / 0.3, before, 1 - t / 0.3, 0)
            k = ease((t - 0.15) / 0.4)
            blend(canvas, words, (width - words.shape[1]) / 2, 1610 + (1 - k) * 40, k)
            movie.add(canvas)
        before = canvas
    seconds = movie.close()
    check_length("app-preview.mp4", seconds, plan)
    return seconds


def check_length(name, seconds, plan):
    if not plan["min"] <= seconds <= plan["max"]:
        print("  Check %s: it's %.1f seconds, and it should be %d to %d. Change its scenes in cut.json."
              % (name, seconds, plan["min"], plan["max"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("folder", help="the daily-film folder from film.py")
    parser.add_argument("only", nargs="*", help="intro, app-preview or clip names")
    args = parser.parse_args()
    folder = Path(args.folder).expanduser()
    cut = json.loads((HERE / "cut.json").read_text())
    cut["icon"] = app_icon(folder, 300)
    clips = {}
    for info in sorted((folder / "clips").glob("*.json")):
        name = info.stem
        if name not in cut["titles"] or not (folder / "clips" / (name + ".mp4")).exists():
            continue
        if not json.loads(info.read_text()).get("ok", True):
            print("Skipping %s: its recording stopped partway." % name)
            continue
        clips[name] = Clip(folder / "clips", name)
    if not clips:
        raise Stop("There are no recordings in %s." % (folder / "clips"))
    if any(c.is_standin for c in clips.values()):
        print("These are stand-in recordings, not the app. Don't post what this makes.")
    out = folder / "videos"
    wanted = args.only or list(clips) + ["intro", "app-preview"]
    for name in wanted:
        if name == "intro":
            seconds = make_intro(cut, clips, out)
        elif name == "app-preview":
            seconds = make_preview(cut, clips, out)
        elif name in clips:
            seconds = make_short(cut, clips[name], out)
        else:
            raise Stop("There's no recording called %s." % name)
        print("%-16s %5.1f s  %5.1f MB" % (name + ".mp4", seconds, (out / (name + ".mp4")).stat().st_size / 1e6))


if __name__ == "__main__":
    try:
        main()
    except Stop as problem:
        sys.exit(str(problem))
