"""App Store app preview (886x1920 portrait, ~24 s): builds app-preview.html, rendered with render.js at 443x960 @2x.

Apple asks that previews show the app itself, so every scene is the app's own UI with a caption on top.
For the safest submission, record the same scenes in the Simulator and use this as the storyboard."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import build
I = build.icon
INK, BG, CARD, MUTED, LINE = "#15171C", "#F3F4F6", "#FCFCFD", "#5E636E", "#DCDFE5"
BLUE, ORANGE, GREEN, TEAL, PINK, VIOLET, RED = "#2560C9", "#C2531F", "#23744A", "#157A97", "#B83A6E", "#4F4FC4", "#C9433A"

# scene start times (s)
T = [0, 5.5, 10.5, 15.5, 20.0]
END = 24.0

def a(name, dur, delay, ease="cubic-bezier(.2,.8,.2,1)"):
    return f"animation:{name} {dur}s {ease} {delay:.2f}s both"

def stop(t, color, ic, title, sub, delay, done=False):
    style = "opacity:.5" if done else ""
    return (f'<div class="stop" style="{a("rise", .45, delay)}"><span class="t">{t}</span><i style="background:{color}">{I(ic)}</i>'
            f'<div style="{style}"><b style="{"text-decoration:line-through" if done else ""}">{title}</b><small>{sub}</small></div></div>')

def caption(text, t0):
    return f'<div class="cap" style="{a("drop", .5, t0 + .05)}">{text}</div>'

def scene(i, inner, last=False):
    t0 = T[i]
    dur = (END if last else T[i + 1]) - t0
    anim = f"animation:{'showStay' if last else 'show'} {dur}s linear {t0}s forwards"
    return f'<section style="{anim}">{inner}</section>'

s1 = scene(0, caption("Your whole day on one timeline", 0) + f'''
<div class="screen">
  <div class="hdr" style="{a('fade', .4, .2)}"><div><p class="eyebrow">Tuesday, Oct 28</p><h1>Today</h1></div>
  <div class="ring"><svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="15" fill="none" stroke="{LINE}" stroke-width="4"/>
  <circle cx="18" cy="18" r="15" fill="none" stroke="{GREEN}" stroke-width="4" stroke-dasharray="94.2" stroke-dashoffset="94.2" style="animation:fill 1.6s ease-out 1.2s forwards;--to:37.7" transform="rotate(-90 18 18)"/></svg><span>6/10</span></div></div>
  <div class="card tl">
    {stop("6:50", VIOLET, "sun", "Wake up", "Slept 7h 20m", .5, True)}
    {stop("7:35", BLUE, "tram", "Leave for the shuttle", "7:45 from 4th & King", .75, True)}
    {stop("10:00", "#6B717D", "calendar", "Standup", "From your calendar", 1.0, True)}
    {stop("12:30", GREEN, "fork", "Lunch", "42 g protein", 1.25, True)}
    <div class="now" style="{a('grow', .6, 2.6, 'ease-out')}">Now · leave in 20 min</div>
    {stop("3:00", ORANGE, "dumbbell", "Leave for the gym", "Push day", 1.5)}
    {stop("5:19", BLUE, "tram", "Caltrain home", "On time", 1.75)}
    {stop("6:45", TEAL, "fridge", "Dinner from the fridge", "Use the chicken first", 2.0)}
  </div>
</div>''')

t = T[1]
dep = lambda time, line, info, color, d: (f'<div class="dep" style="{a("rise", .4, t + d)}"><b class="tm">{time}</b>'
    f'<div><b>{line}</b><small>{info}</small></div><span style="color:{color}">{"On time" if color == GREEN else ("+3 min" if color == ORANGE else "Scheduled")}</span></div>')
s2 = scene(1, caption("Know exactly when to leave", t) + f'''
<div class="screen">
  <div class="hero" style="background:#1F4FA8;{a('fade', .4, t + .15)}">
    <i class="hico">{I("tram")}</i><div><p class="eyebrow light">5:19 PM · 45 min</p><h2>Caltrain home</h2></div>
  </div>
  <div class="leave" style="{a('pop', .5, t + .7)}"><span>Leave by</span><b>5:09</b><small>10 min walk to Sunnyvale</small></div>
  <div class="card">
    <p class="eyebrow" style="margin-bottom:8px">Live · Sunnyvale → San Francisco</p>
    {dep("5:19", "Local", "at San Francisco 6:04 · 45 min", GREEN, 1.3)}
    {dep("5:37", "Express", "at San Francisco 6:12 · 35 min", ORANGE, 1.5)}
    {dep("5:49", "Local", "at San Francisco 6:34 · 45 min", MUTED, 1.7)}
    <p class="credit">Powered by 511.org</p>
  </div>
  <div class="notif" style="{a('drop', .5, t + 2.6)}"><i>{build.LOGO.replace("var(--ink)", INK).replace("var(--bg)", BG)}</i>
    <div><b>Leave in 10 minutes</b><small>for the 5:19 Caltrain from Sunnyvale</small></div></div>
</div>''')

t = T[2]
s3 = scene(2, caption("Snap a meal, get the protein", t) + f'''
<div class="screen">
  <div class="hero" style="background:#1D5E3C;{a('fade', .4, t + .15)}">
    <i class="hico">{I("fork")}</i><div><p class="eyebrow light">12:30 PM</p><h2>Lunch</h2></div>
  </div>
  <div class="photo" style="{a('pop', .5, t + .5)}"><div class="plate"><span class="rice"></span><span class="chick"></span><span class="greens"></span></div>
    <div class="scan" style="animation:scan 1.1s ease-in-out {t + 1.0:.2f}s 2 both"></div></div>
  <div class="card" style="{a('rise', .45, t + 2.2)}">
    <b class="meal">Chicken rice bowl</b>
    <div class="macros"><div><b>620</b><small>kcal</small></div><div><b style="color:{GREEN}">42 g</b><small>protein</small></div><div><b>68 g</b><small>carbs</small></div></div>
  </div>
  <div class="card" style="{a('rise', .45, t + 2.6)}">
    <div class="pbar-l"><b>Protein today</b><span>102 / 140 g</span></div>
    <div class="pbar"><span style="animation:bar 1.2s ease-out {t + 3.0:.2f}s both;--from:43%;--to:73%"></span></div>
  </div>
</div>''')

t = T[3]
s4 = scene(3, caption("Train with a plan", t) + f'''
<div class="screen">
  <div class="hero" style="background:#8E3A13;{a('fade', .4, t + .15)}">
    <i class="hico">{I("dumbbell")}</i><div><p class="eyebrow light">3:15 PM · 52 min</p><h2>Push day</h2></div>
  </div>
  <div class="card">
    <div class="ex"><b>Bench press</b><small>last time 145 × 10, 10, 10</small></div>
    <div class="sets">
      <span style="{a('pop', .35, t + .8)}">150 × 9 ✓</span><span style="{a('pop', .35, t + 1.3)}">150 × 8 ✓</span><span style="{a('pop', .35, t + 1.8)}">150 × 8 ✓</span>
    </div>
    <div class="badge" style="{a('pop', .45, t + 2.4)}">+5 lb · every set hit 10 last time</div>
  </div>
  <div class="card" style="{a('rise', .4, t + 2.9)}">
    <div class="ex"><b>Overhead press</b><small>next: 85 × 9 (add a rep)</small></div>
  </div>
  <div class="card" style="{a('rise', .4, t + 3.1)}">
    <div class="ex"><b>Incline dumbbell press</b><small>next: 50 × 10 (add a rep)</small></div>
  </div>
  <div class="card week" style="{a('rise', .4, t + 3.3)}"><b>3 of 3</b><small>workouts this week</small></div>
</div>''')

t = T[4]
logo = build.LOGO.replace("var(--ink)", "#F2F3F5").replace("var(--bg)", INK)
s5 = scene(4, f'''<div class="endc">
  <div class="logo" style="{a('pop', .5, t + .1)}">{logo}</div>
  <h1 style="{a('rise', .5, t + .4)}">Daily</h1>
  <p style="{a('rise', .5, t + .7)}">Commute, gym and meals,<br>planned on one timeline.</p>
</div>''', last=True)

CSS = f"""
*{{box-sizing:border-box;margin:0}}
html,body{{width:443px;height:960px;overflow:hidden;background:{BG}}}
body{{font-family:"Atkinson Hyperlegible",sans-serif;-webkit-font-smoothing:antialiased;color:{INK}}}
section{{position:absolute;inset:0;opacity:0;background:{BG}}}
h1,h2,b.tm,.ring span,.leave b,.macros b,.week b,.endc h1{{font-family:"Bricolage Grotesque",sans-serif}}
@keyframes show{{0%{{opacity:1}}99.9%{{opacity:1}}100%{{opacity:0}}}}
@keyframes showStay{{0%{{opacity:1}}100%{{opacity:1}}}}
@keyframes rise{{from{{opacity:0;transform:translateY(14px)}}to{{opacity:1;transform:none}}}}
@keyframes drop{{from{{opacity:0;transform:translateY(-14px)}}to{{opacity:1;transform:none}}}}
@keyframes fade{{from{{opacity:0}}to{{opacity:1}}}}
@keyframes pop{{from{{opacity:0;transform:scale(.8)}}to{{opacity:1;transform:none}}}}
@keyframes grow{{from{{opacity:0;clip-path:inset(0 100% 0 0)}}to{{opacity:1;clip-path:inset(0 0 0 0)}}}}
@keyframes fill{{to{{stroke-dashoffset:var(--to)}}}}
@keyframes bar{{from{{width:var(--from)}}to{{width:var(--to)}}}}
@keyframes scan{{0%{{top:0;opacity:0}}20%{{opacity:1}}80%{{opacity:1}}100%{{top:100%;opacity:0}}}}
.cap{{position:absolute;left:0;right:0;top:0;height:200px;background:{INK};color:#F2F3F5;padding:64px 28px 0;
  font:800 38px/1.04 "Bricolage Grotesque",sans-serif;letter-spacing:-1px}}
.screen{{position:absolute;left:0;right:0;top:200px;bottom:0;padding:24px 18px;display:flex;flex-direction:column;gap:18px}}
.eyebrow{{font-size:15px;font-weight:700;color:{MUTED}}} .eyebrow.light{{color:rgba(255,255,255,.8)}}
.hdr{{display:flex;justify-content:space-between;align-items:center;padding:0 6px}}
.hdr h1{{font-size:44px;font-weight:800;letter-spacing:-1.2px;line-height:1}}
.ring{{position:relative;width:74px;height:74px}} .ring svg{{width:74px;height:74px}}
.ring span{{position:absolute;inset:0;display:grid;place-items:center;font-weight:800;font-size:18px}}
.card{{background:{CARD};border-radius:26px;padding:18px 16px}}
.notif{{background:rgba(250,250,252,.96);border-radius:22px;padding:14px 16px;display:grid;grid-template-columns:40px 1fr;gap:12px;align-items:center;box-shadow:0 12px 30px -10px rgba(0,0,0,.35)}}
.notif i{{width:40px;height:40px;border-radius:10px;background:{INK};display:grid;place-items:center}} .notif i svg{{width:26px;height:26px}}
.notif b{{font-size:16px;display:block}} .notif small{{font-size:15px;color:{MUTED}}}
.tl{{position:relative}} .tl::before{{content:"";position:absolute;left:93px;top:30px;bottom:30px;border-left:3px dashed {LINE}}}
.stop{{display:grid;grid-template-columns:52px 46px 1fr;gap:8px;align-items:center;padding:8px 0;position:relative}}
.stop .t{{font:700 16px/1 "Bricolage Grotesque",sans-serif;color:{MUTED};text-align:right}}
.stop i{{width:44px;height:44px;border-radius:99px;display:grid;place-items:center;color:#fff;z-index:1}}
.stop i svg{{width:19px;height:19px}}
.stop b{{display:block;font-size:20px;line-height:1.2}} .stop small{{display:block;font-size:15px;color:{MUTED}}}
.now{{margin:4px 0 4px 58px;display:flex;align-items:center;gap:8px;color:{RED};font:700 15px/1 "Atkinson Hyperlegible",sans-serif}}
.now::before{{content:"";width:11px;height:11px;border-radius:9px;background:{RED}}}
.now::after{{content:"";flex:1;height:3px;background:{RED}}}
.hero{{border-radius:28px;padding:30px 22px;color:#fff;display:flex;gap:16px;align-items:center}}
.hico{{width:60px;height:60px;border-radius:99px;background:rgba(255,255,255,.18);display:grid;place-items:center}}
.hico svg{{width:28px;height:28px}}
.hero h2{{font-size:34px;font-weight:800;letter-spacing:-.8px;line-height:1.05}}
.leave{{background:{CARD};border-radius:26px;padding:16px 20px;display:grid;grid-template-columns:auto 1fr;column-gap:14px;align-items:baseline}}
.leave span{{font-weight:700;color:{MUTED};font-size:18px}} .leave b{{font-size:54px;font-weight:800;color:{BLUE};letter-spacing:-1.5px;line-height:1}}
.leave small{{grid-column:1/3;color:{MUTED};font-size:15px}}
.dep{{display:grid;grid-template-columns:70px 1fr auto;gap:8px;align-items:center;padding:14px 0;border-top:1px solid {LINE}}}
.dep .tm{{font-size:22px;font-weight:800}} .dep b{{font-size:17px}} .dep small{{display:block;font-size:14px;color:{MUTED}}}
.dep span{{font-weight:700;font-size:15px}}
.credit{{font-size:12px;color:{MUTED};margin-top:8px;text-align:right}}
.photo{{position:relative;height:330px;border-radius:26px;overflow:hidden;background:linear-gradient(160deg,#3B4A3F,#1E2621);display:grid;place-items:center}}
.plate{{position:relative;width:200px;height:200px;border-radius:50%;background:#EDEAE2;box-shadow:0 10px 30px rgba(0,0,0,.35)}}
.plate span{{position:absolute;border-radius:50%}}
.rice{{left:30px;top:40px;width:110px;height:110px;background:#F8F6F0}}
.chick{{left:95px;top:55px;width:80px;height:70px;background:#C58A4E;border-radius:40% 50% 45% 50%}}
.greens{{left:70px;top:120px;width:70px;height:50px;background:#4F8A3C}}
.scan{{position:absolute;left:0;right:0;height:4px;background:#7FE0A6;box-shadow:0 0 18px #7FE0A6}}
.meal{{font-size:22px;display:block;margin-bottom:10px}}
.macros{{display:grid;grid-template-columns:repeat(3,1fr);text-align:center}}
.macros b{{font-size:28px;font-weight:800;display:block}} .macros small{{color:{MUTED};font-size:14px}}
.pbar-l{{display:flex;justify-content:space-between;font-size:17px;margin-bottom:8px}} .pbar-l span{{color:{MUTED}}}
.pbar{{height:14px;border-radius:9px;background:{LINE};overflow:hidden}} .pbar span{{display:block;height:100%;background:{GREEN};border-radius:9px}}
.ex b{{font-size:21px;display:block}} .ex small{{color:{MUTED};font-size:15px}}
.sets{{display:flex;gap:8px;margin:12px 0}} .sets span{{background:#FBEBE3;color:{ORANGE};font-weight:700;font-size:16px;padding:9px 12px;border-radius:12px}}
.badge{{display:inline-block;background:{ORANGE};color:#fff;font-weight:700;font-size:16px;padding:9px 14px;border-radius:99px}}
.week{{display:flex;align-items:baseline;gap:10px}} .week b{{font-size:34px;font-weight:800;color:{PINK}}} .week small{{color:{MUTED};font-size:16px}}
.endc{{position:absolute;inset:0;background:{INK};color:#F2F3F5;display:flex;flex-direction:column;justify-content:center;align-items:center;gap:18px;text-align:center}}
.endc .logo svg{{width:110px;height:110px}}
.endc h1{{font-size:64px;font-weight:800;letter-spacing:-2px}}
.endc p{{font-size:24px;color:#9AA0AB;line-height:1.35}}
"""

html = f"""<!doctype html><html><head><meta charset="utf-8"><title>Daily app preview</title>
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque" rel="stylesheet">
<style>{CSS}</style></head><body>{s1}{s2}{s3}{s4}{s5}</body></html>"""
open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "app-preview.html"), "w").write(html)
print("ok")
