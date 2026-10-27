"""Builds TikTok slideshow slides (540x960 CSS px, rendered at 2x = 1080x1920) into site/tiktok/<set>/NN.html."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import build  # site/build.py, for icons and the logo
I = build.icon
OUT = os.path.dirname(os.path.abspath(__file__))

CSS = """
*{box-sizing:border-box;margin:0}
html,body{width:540px;height:960px;overflow:hidden}
body{font-family:"Atkinson Hyperlegible",sans-serif;-webkit-font-smoothing:antialiased;position:relative}
.d{font-family:"Bricolage Grotesque",sans-serif}
/* TikTok covers the bottom ~260px and the right ~90px with its own UI: keep text clear of both. */
.safe{position:absolute;left:36px;right:84px;top:96px;bottom:270px;display:flex;flex-direction:column}
.tag{font-size:17px;font-weight:700;letter-spacing:.2px;opacity:.75}
.num{font-family:"Bricolage Grotesque",sans-serif;font-weight:800;font-size:130px;line-height:.85;letter-spacing:-6px}
h1{font-family:"Bricolage Grotesque",sans-serif;font-weight:800;font-size:58px;line-height:.98;letter-spacing:-2px;font-variation-settings:"wdth" 88}
h2{font-family:"Bricolage Grotesque",sans-serif;font-weight:800;font-size:52px;line-height:1.0;letter-spacing:-1.5px}
p{font-size:26px;line-height:1.36}
.logo svg{width:40px;height:40px}
.safe{justify-content:safe center}
.card{background:#FCFCFD;border-radius:28px;padding:20px 18px;color:#15171C}
.row{display:grid;grid-template-columns:58px 46px 1fr;gap:8px;align-items:center;padding:8px 0}
.row .t{font:700 16px/1 "Bricolage Grotesque",sans-serif;color:#5E636E;text-align:right}
.row i{width:46px;height:46px;border-radius:99px;display:grid;place-items:center;color:#fff}
.row i svg{width:19px;height:19px}
.row b{display:block;font-size:22px;line-height:1.2} .row small{display:block;font-size:17px;color:#5E636E}
.now{margin:4px 0 4px 58px;display:flex;align-items:center;gap:8px;color:#C9433A;font:700 15px/1 "Atkinson Hyperlegible",sans-serif}
.now:before{content:"";width:10px;height:10px;border-radius:9px;background:#C9433A}
.now:after{content:"";flex:1;height:3px;background:#C9433A}
.pill{display:inline-flex;align-items:center;gap:8px;border-radius:99px;padding:10px 16px;font-weight:700;font-size:18px}
.dots{position:absolute;top:58px;left:36px;display:flex;gap:6px}
.dots span{width:22px;height:4px;border-radius:2px;background:currentColor;opacity:.25}
.dots span.on{opacity:.9}
"""

def page(bg, fg, inner, idx, total):
    dots = "".join(f'<span class="{"on" if i == idx else ""}"></span>' for i in range(total))
    return f"""<!doctype html><html><head><meta charset="utf-8">
<link href="https://fonts.googleapis.com/css2?family=Bricolage+Grotesque" rel="stylesheet">
<style>{CSS}</style></head>
<body style="background:{bg};color:{fg}"><div class="dots" style="color:{fg}">{dots}</div>{inner}</body></html>"""

def row(t, color, ic, title, sub, done=False):
    op = "opacity:.55;" if done else ""
    bg = color
    return (f'<div class="row" style="{op}"><span class="t">{t}</span><i style="background:{bg}">{I(ic)}</i>'
            f'<div><b style="{"text-decoration:line-through" if done else ""}">{title}</b><small>{sub}</small></div></div>')

INK, BG, CARD, MUTED = "#15171C", "#F3F4F6", "#FCFCFD", "#5E636E"
BLUE, ORANGE, GREEN, TEAL, PINK, VIOLET = "#2560C9", "#C2531F", "#23744A", "#157A97", "#B83A6E", "#4F4FC4"

def app_slide(headline, body, card):
    return f'''<div class="safe" style="gap:16px">
<div class="logo" style="display:flex;align-items:center;gap:10px">{build.LOGO.replace("var(--ink)", INK).replace("var(--bg)", BG)}<span class="d" style="font-weight:800;font-size:26px">Daily</span></div>
<h2>{headline}</h2><p style="color:{MUTED}">{body}</p>{card}
<span class="pill" style="background:{INK};color:{BG};align-self:flex-start">Daily · iPhone &amp; Mac · link in bio</span></div>'''

GYM = [
    (INK, "#F2F3F5", '''<div class="safe" style="justify-content:center;gap:22px">
<p class="tag">90-minute Caltrain commute</p>
<h1>How I still hit the gym 3x a week with a 90-minute commute</h1>
<p style="color:#9AA0AB">4 things that actually made it stick →</p></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:18px"><span class="num" style="color:{ORANGE}">1</span>
<h2>Gym near work, not near home</h2>
<p style="color:{MUTED}">Leave work at 3, train, then take the train home from there. By the time you're home the gym is already done.</p>
<div class="card">{row("3:00", ORANGE, "dumbbell", "Leave work for the gym", "Push day")}{row("5:19", BLUE, "tram", "Caltrain home", "From Sunnyvale")}</div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:18px"><span class="num" style="color:{BLUE}">2</span>
<h2>Plan backwards from the train, not the alarm</h2>
<p style="color:{MUTED}">The train won't wait. Work out when you have to walk out the door, then count back to your alarm.</p>
<div class="card" style="text-align:center"><p class="d" style="font-weight:800;font-size:66px;letter-spacing:-2px;color:{BLUE};line-height:1">7:35</p><p style="font-size:18px;color:{MUTED}">leave by · 7:45 shuttle · 10 min walk</p></div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:18px"><span class="num" style="color:{GREEN}">3</span>
<h2>Pick dinner before you're starving</h2>
<p style="color:{MUTED}">Not decided by lunch? It's takeout. Plan it in the morning from what's already in the fridge.</p>
<div class="card">{row("12:30", GREEN, "fork", "Lunch", "42 g protein", True)}{row("6:45", TEAL, "fridge", "Dinner: chicken fried rice", "Uses the chicken before Thursday")}</div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:18px"><span class="num" style="color:{PINK}">4</span>
<h2>Count good weeks, not perfect days</h2>
<p style="color:{MUTED}">3 sessions in a week is a win, even if Wednesday fell apart. Missing one day doesn't break the streak.</p>
<div class="card" style="display:flex;justify-content:space-between;align-items:center"><div><p class="d" style="font-weight:800;font-size:44px;line-height:1">6 weeks</p><p style="font-size:17px;color:{MUTED}">in a row with 3+ workouts</p></div><span class="pill" style="background:#FBE7EF;color:{PINK}">3 / 3 this week</span></div></div>'''),
    (BG, INK, app_slide("So I put it all on one timeline",
        "Commute, gym, meals and meetings in one app that tells me when to leave.",
        f'''<div class="card">{row("7:35", BLUE, "tram", "Leave for the shuttle", "7:45 from 4th & King", True)}{row("12:30", GREEN, "fork", "Lunch", "42 g protein", True)}<div class="now">Now · leave in 20 min</div>{row("3:00", ORANGE, "dumbbell", "Leave for the gym", "Push day")}{row("5:19", BLUE, "tram", "Caltrain home", "On time")}</div>''')),
]

CHICKEN = [
    (TEAL, "#F7FAFB", '''<div class="safe" style="justify-content:center;gap:22px">
<p class="tag">Meal prep that doesn't get boring</p>
<h1>One roast chicken. Four different dinners.</h1>
<p style="opacity:.85">Cook once on Monday and don't eat the same thing twice →</p></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:16px"><p class="tag" style="color:{TEAL}">Monday</p><h2>Roast a whole chicken</h2>
<p style="color:{MUTED}">Eat the legs tonight. Pull the breast meat and keep the carcass. That's the next three nights started.</p>
<div class="card"><p style="font-size:22px"><b>Fridge after Monday</b></p><p style="font-size:21px;color:{MUTED};line-height:1.7">Pulled chicken · use by Thu<br>Carcass · use by Wed<br>Rice · use by Fri</p></div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:16px"><p class="tag" style="color:{TEAL}">Tuesday</p><h2>Chicken tacos</h2>
<p style="color:{MUTED}">Warm the chicken with cumin and lime. Tortillas, cabbage, salsa. 15 minutes.</p>
<div class="card"><p style="font-size:22px"><b>Buy:</b> tortillas, cabbage, lime</p></div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:16px"><p class="tag" style="color:{TEAL}">Wednesday</p><h2>Fried rice</h2>
<p style="color:{MUTED}">Day-old rice, the rest of the chicken, frozen peas, two eggs, soy sauce. The best use of leftovers there is.</p>
<div class="card"><p style="font-size:22px"><b>Buy:</b> nothing</p></div></div>'''),
    (BG, INK, f'''<div class="safe" style="gap:16px"><p class="tag" style="color:{TEAL}">Thursday</p><h2>Chicken soup from the carcass</h2>
<p style="color:{MUTED}">Simmer the bones with an onion and carrots for an hour. Noodles in at the end.</p>
<div class="card"><p style="font-size:22px"><b>Buy:</b> carrots, noodles</p><p style="font-size:16px;color:{MUTED};margin-top:6px">4 dinners · one shop · nothing thrown out</p></div></div>'''),
    (BG, INK, app_slide("I plan these from what's already in my fridge",
        "It tracks what to use first and plans dinners around it.",
        f'''<div class="card"><p style="font-size:15px;font-weight:700;color:{MUTED};margin-bottom:6px">USE FIRST</p>
<div style="display:flex;justify-content:space-between;font-size:21px;padding:7px 0"><b>Pulled chicken</b><span style="color:{ORANGE};font-weight:700">2 days</span></div>
<div style="display:flex;justify-content:space-between;font-size:21px;padding:7px 0"><b>Cooked rice</b><span style="color:{ORANGE};font-weight:700">3 days</span></div>
<div style="display:flex;justify-content:space-between;font-size:21px;padding:7px 0"><b>Cabbage</b><span style="color:{GREEN};font-weight:700">6 days</span></div>
<span class="pill" style="margin-top:10px;background:{TEAL};color:#fff">Plan dinners from this</span></div>''')),
]

for name, slides in (("gym-commute", GYM), ("one-chicken", CHICKEN)):
    d = os.path.join(OUT, name)
    os.makedirs(d, exist_ok=True)
    for i, (bg, fg, inner) in enumerate(slides):
        open(os.path.join(d, f"{i + 1:02d}.html"), "w").write(page(bg, fg, inner, i, len(slides)))
print("ok")
