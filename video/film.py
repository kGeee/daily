#!/usr/bin/env python3
"""Films Daily in the iPhone Simulator: one clip per task, plus full-size screenshots.

    python3 video/film.py                     the clips and screenshots for the free 1.0
    python3 video/film.py food gym            only these clips
    python3 video/film.py --gym-redesign      with the "lift the bar" gym (branch gym-lift-the-bar)
    python3 video/film.py --with BRANCH       with another branch, such as the new Today design
    python3 video/film.py --pro               the Daily Pro clips; needs Daily/Secrets/TesterKey.txt

It works in a copy of the project under a temporary folder, on a Simulator of its own, with sample data, so
nothing in your project folder, your other Simulators or your real Daily data is touched. Both are deleted at
the end. The results go to ~/Desktop/daily-film. Needs Xcode and nothing else.
"""
import argparse
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
FREE_V1 = "app-store-free-v1"
GYM = "gym-lift-the-bar"
# Test name -> clip. The number in the name is the order they run in.
CLIPS = {
    "today": "test01Today", "log": "test02Log", "food": "test03Food", "groceries": "test04Groceries",
    "cook": "test05Cook", "gym": "test06Gym", "gymdone": "test07GymDone", "week": "test08Week",
}
PRO_CLIPS = {"plan": "test30Plan", "estimate": "test31Estimate", "ideas": "test32Ideas"}
# The 6.9 inch size: App Store screenshots and previews both take it. Newest first.
PHONES = ["iPhone 18 Pro Max", "iPhone 17 Pro Max", "iPhone 16 Pro Max", "iPhone 15 Pro Max"]
SIMULATOR = "Daily Film"
NEEDS_GB = 8
CHAT_LIMIT = 28 * 1024 * 1024


class Stop(Exception):
    """Something the person has to sort out; shown without a traceback."""


def run(*args, cwd=None, check=True):
    done = subprocess.run([str(a) for a in args], cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if check and done.returncode != 0:
        raise Stop("%s failed:\n%s" % (" ".join(str(a) for a in args[:4]), (done.stderr or done.stdout).strip()[-1500:]))
    return done.stdout.strip()


def say(text):
    print(text, flush=True)


# ---------- the project ----------

def is_included(branch, cwd):
    return subprocess.run(["git", "merge-base", "--is-ancestor", branch, "HEAD"], cwd=str(cwd),
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0


def copy_project(work, out, branches, pro):
    """A worktree of this commit in the temporary folder, with the branches to film merged in."""
    copy = work / "daily"
    run("git", "fetch", "--quiet", "origin", "+refs/heads/*:refs/remotes/origin/*", cwd=REPO)
    run("git", "worktree", "add", "--quiet", "--detach", copy, "HEAD", cwd=REPO)
    for branch in branches:
        ref = branch if "/" in branch else "origin/" + branch
        if subprocess.run(["git", "rev-parse", "--verify", "--quiet", ref + "^{commit}"], cwd=str(copy),
                          stdout=subprocess.DEVNULL).returncode != 0:
            if branch == FREE_V1:
                continue  # merged and deleted
            raise Stop("There's no branch called %s on GitHub." % branch)
        if is_included(ref, copy):
            continue
        say("  adding %s" % branch)
        merged = subprocess.run(["git", "-c", "user.name=Daily Film", "-c", "user.email=film@localhost",
                                 "merge", "--quiet", "--no-edit", ref], cwd=str(copy), stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        if merged.returncode != 0:
            raise Stop("%s doesn't merge cleanly with this branch:\n%s" % (branch, merged.stdout.strip()[-800:]))
    # The end card shows the icon of the build that was filmed.
    icon = copy / "Daily" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
    if icon.exists():
        shutil.copy(str(icon), str(out / "icon.png"))
    if pro:
        key = find_tester_key()
        shutil.copy(str(key), str(copy / "Daily" / "Secrets" / "TesterKey.txt"))
    return copy


def find_tester_key():
    """Gitignored, so it's only in the folder you normally work in. Never printed."""
    for line in run("git", "worktree", "list", "--porcelain", cwd=REPO).splitlines():
        if line.startswith("worktree "):
            key = Path(line[len("worktree "):]) / "Daily" / "Secrets" / "TesterKey.txt"
            if key.exists():
                return key
    raise Stop("The Pro clips use real AI answers, so they need Daily/Secrets/TesterKey.txt in your project folder.")


# ---------- the Simulator ----------

def make_simulator():
    lists = json.loads(run("xcrun", "simctl", "list", "-j"))
    for devices in lists["devices"].values():
        for device in devices:
            if device["name"] == SIMULATOR:
                run("xcrun", "simctl", "delete", device["udid"], check=False)
    runtimes = [r for r in lists["runtimes"] if r.get("isAvailable") and r["name"].startswith("iOS")]
    if not runtimes:
        raise Stop("Xcode has no iOS Simulator yet. Add one in Xcode > Settings > Components, then run this again.")
    runtimes.sort(key=lambda r: [int(n) for n in re.findall(r"\d+", r["version"])], reverse=True)
    for runtime in runtimes:
        supported = {t["name"]: t["identifier"] for t in runtime.get("supportedDeviceTypes", lists["devicetypes"])}
        for phone in PHONES:
            if phone in supported:
                udid = run("xcrun", "simctl", "create", SIMULATOR, supported[phone], runtime["identifier"])
                return udid, "%s, %s" % (phone, runtime["name"])
    raise Stop("Xcode has none of these Simulators: %s." % ", ".join(PHONES))


def boot(udid):
    run("xcrun", "simctl", "boot", udid)
    run("xcrun", "simctl", "bootstatus", udid, "-b")
    run("xcrun", "simctl", "ui", udid, "appearance", "light", check=False)
    # New Simulators explain swipe typing over the keyboard the first time it opens.
    for domain in ("com.apple.Preferences", "com.apple.keyboard.preferences"):
        run("xcrun", "simctl", "spawn", udid, "defaults", "write", domain, "DidShowContinuousPathIntroduction",
            "-bool", "true", check=False)


def status_bar(udid, clock):
    """Full battery and signal, and the same time as the app shows."""
    run("xcrun", "simctl", "status_bar", udid, "override", "--time", clock, "--dataNetwork", "wifi",
        "--wifiMode", "active", "--wifiBars", "3", "--cellularMode", "active", "--cellularBars", "4",
        "--batteryState", "charged", "--batteryLevel", "100", check=False)


# ---------- recording ----------

class Recorder:
    """One `simctl recordVideo`."""

    def __init__(self, udid, path, log):
        self.log = open(str(log), "w+")
        self.process = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec", "h264", "--force",
                                         str(path)], stdout=self.log, stderr=subprocess.STDOUT)
        end = time.time() + 20
        while time.time() < end:
            if "Recording started" in Path(self.log.name).read_text():
                break
            if self.process.poll() is not None:
                raise Stop("The Simulator couldn't record:\n" + Path(self.log.name).read_text()[-600:])
            time.sleep(0.02)
        self.started = time.time()

    def stop(self):
        if self.process.poll() is None:
            self.process.send_signal(signal.SIGINT)
            try:
                self.process.wait(timeout=30)
            except subprocess.TimeoutExpired:
                self.process.kill()
        self.log.close()


def film(copy, work, out, udid, tests, pro):
    talk = work / "talk"
    talk.mkdir()
    env = dict(os.environ)
    # xcodebuild hands TEST_RUNNER_X to the tests as X.
    env["TEST_RUNNER_DAILY_FILM_DIR"] = str(talk)
    env["TEST_RUNNER_DAILY_DEMO_AI"] = "1" if pro else "0"
    only = ["-only-testing:DailyFilm/FilmTests/" + t for t in ["test00Permissions"] + tests]
    log = open(str(out / "film.log"), "w")
    tester = subprocess.Popen(["xcodebuild", "test-without-building", "-project", "Daily.xcodeproj", "-scheme",
                               "DailyFilm", "-destination", "id=" + udid, "-derivedDataPath", str(work / "build"),
                               "-parallel-testing-enabled", "NO"] + only,
                              cwd=str(copy), env=env, stdout=log, stderr=subprocess.STDOUT)
    clips = {}
    recorder = None
    current = None
    try:
        while True:
            over = tester.poll() is not None
            for ready in sorted(talk.glob("ready-*.json")):
                info = json.loads(ready.read_text())
                ready.unlink()
                if recorder:  # the last test died without saying it was done
                    recorder.stop()
                current = info["clip"]
                status_bar(udid, info["clock"])
                time.sleep(0.4)
                recorder = Recorder(udid, work / (current + ".mp4"), work / (current + ".log"))
                (talk / ("rolling-" + current)).touch()
                say("  filming %s" % current)
            for done in sorted(talk.glob("done-*.json")):
                info = json.loads(done.read_text())
                done.unlink()
                started = recorder.started if recorder else time.time()
                if recorder:
                    recorder.stop()
                    recorder = None
                for beat in info["beats"]:
                    beat["t"] = round(beat.pop("at") - started, 3)
                # A take that broke off never replaces a good one from an earlier run.
                folder = out / ("clips" if info["ok"] else "failed")
                folder.mkdir(exist_ok=True)
                shutil.move(str(work / (info["clip"] + ".mp4")), str(folder / (info["clip"] + ".mp4")))
                (folder / (info["clip"] + ".json")).write_text(json.dumps(info, indent=1))
                clips[info["clip"]] = info["ok"]
                (talk / ("saved-" + info["clip"])).touch()
            if over:
                break
            time.sleep(0.03)
    finally:
        if recorder:
            recorder.stop()
        if tester.poll() is None:
            tester.terminate()
        log.close()
    stills = talk / "stills"
    if stills.exists():
        (out / "stills").mkdir(exist_ok=True)
        for picture in sorted(stills.glob("*.png")):
            shutil.copy(str(picture), str(out / "stills" / picture.name))
    return clips


# ---------- wrapping up ----------

def pack(out):
    """Zips small enough to send in the chat (30 MB each)."""
    for old in out.glob("daily-film*.zip"):
        old.unlink()
    files = sorted(p for folder in ("clips", "stills") for p in (out / folder).glob("*") if p.is_file())
    if (out / "icon.png").exists():
        files.insert(0, out / "icon.png")
    parts, size = [[]], 0
    for f in files:
        bytes_ = f.stat().st_size
        if parts[-1] and size + bytes_ > CHAT_LIMIT:
            parts.append([])
            size = 0
        parts[-1].append(f)
        size += bytes_
    names = []
    for i, part in enumerate(parts):
        if not part:
            continue
        name = out / ("daily-film.zip" if len(parts) == 1 else "daily-film-%d.zip" % (i + 1))
        with zipfile.ZipFile(str(name), "w", zipfile.ZIP_STORED) as z:
            for f in part:
                z.write(str(f), str(f.relative_to(out)))
        names.append(name)
    return names


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("clips", nargs="*", help="which clips (all of them if you name none)")
    parser.add_argument("--gym-redesign", action="store_true")
    parser.add_argument("--with", dest="extra", action="append", default=[], metavar="BRANCH")
    parser.add_argument("--pro", action="store_true")
    parser.add_argument("--out", default=str(Path.home() / "Desktop" / "daily-film"))
    parser.add_argument("--keep", action="store_true", help="keep the temporary project and Simulator")
    args = parser.parse_args()

    known = PRO_CLIPS if args.pro else CLIPS
    unknown = [c for c in args.clips if c not in known]
    if unknown:
        raise Stop("I don't know %s. The clips are: %s." % (", ".join(unknown), ", ".join(known)))
    wanted = args.clips or list(known)
    tests = [known[c] for c in known if c in wanted]
    if not args.pro and not args.clips:
        tests.append("test20Stills")

    if sys.platform != "darwin" and not os.environ.get("DAILY_FILM_FAKE"):
        raise Stop("This needs a Mac with Xcode.")
    if not shutil.which("xcodebuild"):
        raise Stop("Xcode isn't installed, or its command line tools aren't selected.")
    free = shutil.disk_usage(str(Path.home())).free / 1e9
    if free < NEEDS_GB and not os.environ.get("DAILY_FILM_FAKE"):
        raise Stop("This needs about %d GB free while it runs, and there are %.1f GB. Free up some space first."
                   % (NEEDS_GB, free))

    # Pro clips and the free ones go in separate folders, so one never overwrites the other.
    out = Path(args.out).expanduser() / ("pro" if args.pro else "")
    (out / "clips").mkdir(parents=True, exist_ok=True)
    branches = ["main"] + ([] if args.pro else [FREE_V1]) + ([GYM] if args.gym_redesign else []) + args.extra

    # /tmp, because Simulator processes can always write there.
    work = Path(tempfile.mkdtemp(prefix="daily-film-", dir="/tmp")).resolve()
    udid = None
    began = time.time()
    try:
        say("1 of 4  Copying the project")
        copy = copy_project(work, out, branches, args.pro)
        say("2 of 4  Making a Simulator")
        udid, phone = make_simulator()
        say("  " + phone)
        say("3 of 4  Building Daily (the slow part the first time)")
        build = subprocess.run(["xcodebuild", "build-for-testing", "-project", "Daily.xcodeproj", "-scheme", "DailyFilm",
                                "-destination", "id=" + udid, "-derivedDataPath", str(work / "build")],
                               cwd=str(copy), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        (out / "build.log").write_text(build.stdout)
        if build.returncode != 0:
            errors = [l for l in build.stdout.splitlines() if "error:" in l]
            raise Stop("Daily didn't build. Send me these lines:\n%s" % "\n".join(dict.fromkeys(errors[:12])))
        boot(udid)
        say("4 of 4  Filming (leave the Simulator alone while it runs)")
        clips = film(copy, work, out, udid, tests, args.pro)
    finally:
        if args.keep:
            say("Kept: %s" % work)
        else:
            if udid:
                run("xcrun", "simctl", "shutdown", udid, check=False)
                run("xcrun", "simctl", "delete", udid, check=False)
            run("git", "worktree", "remove", "--force", work / "daily", cwd=REPO, check=False)
            shutil.rmtree(str(work), ignore_errors=True)

    zips = pack(out)
    say("")
    missing = [c for c in wanted if not clips.get(c)]
    say("Filmed: %s" % (", ".join(c for c in wanted if clips.get(c)) or "nothing"))
    if missing:
        say("Didn't work: %s. Why is in %s." % (", ".join(missing), out / "film.log"))
        for line in (out / "film.log").read_text().splitlines():
            if "error:" in line:
                say("  " + line.split("error:", 1)[1].strip()[:200])
    say("Took %d min. Send me: %s" % (round((time.time() - began) / 60), ", ".join(str(z) for z in zips) or "film.log"))
    return 1 if missing else 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Stop as problem:
        sys.exit("\n" + str(problem))
    except KeyboardInterrupt:
        sys.exit("\nStopped.")
