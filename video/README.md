# Daily's videos

One command films the clips in the iPhone Simulator, a second one turns them into finished videos.

```sh
python3 video/film.py                              # on a Mac with Xcode
uv run video/edit/edit.py ~/Desktop/daily-film     # needs ffmpeg and uv
```

`film.py` works in a temporary copy, on a Simulator it makes for itself ("Daily Film", 6.9 inch), with made-up
data. It deletes both when it's done and leaves `~/Desktop/daily-film`: `clips`, `stills`, `icon.png`, the logs and
a zip. It needs about 8 GB free while it runs (an estimate; it checks first). It always films `main`, plus the free
1.0 branch `app-store-free-v1` until that's merged.

| To film | Run |
| --- | --- |
| One clip again | `python3 video/film.py food` |
| The "lift the bar" gym | `python3 video/film.py gym gymdone --gym-redesign` |
| Another branch, such as a new Today | `python3 video/film.py --with BRANCH` |
| The Daily Pro clips (real AI answers, uses `TesterKey.txt`) | `python3 video/film.py --pro` |

## The clips

Lengths are for the finished short video, from the edit's test. In the order of the intro:

| Clip | Shows | Taps | Title | About |
| --- | --- | --- | --- | --- |
| `today` | The day on one timeline, and when to leave | Scrolls down twice | Know what's next, and when to leave. | 11 s |
| `log` | Water, then the last check-off, which closes the day | +, +16 oz, Close, circle next to Start the laundry | Log water in two taps. Tick off the rest. | 15 s |
| `food` | Dinner from a saved recipe | + next to Dinner, Cooked, Chicken burrito bowls, Save dinner | Dinner, logged from your own recipe. | 13 s |
| `groceries` | Recipe to list to kitchen | Hold the recipe, Add ingredients to this trip, three items, Put checked away | A recipe becomes your shopping list. | 16 s |
| `cook` | Cook mode with a timer | Start cooking, Next, Start 8 min timer | Cook it one step at a time. | 12 s |
| `gym` | Two sets, the rest timer, progress | Start Chest, first set, second set, Bench press | Tick off a set. Your rest starts itself. | 16 s |
| `gymdone` | The last set and the summary | Last set, Finish workout | See what the workout added up to. | 10 s |
| `week` | The Week tab, then the recap | Week recap, through two pages | Then look back on your week. | 13 s |

Everything above is in the free 1.0. For later, with `--pro`: `plan` (say your day), `estimate` (describe a meal),
`ideas` (dinner from your kitchen).

## The videos

- **Short clips**, 1080 x 1920: one title, the whole screen, an end card.
- **`intro.mp4`**, 1080 x 1920, 60 to 90 seconds: opens on four one-second moments, then all eight clips.
- **`app-preview.mp4`**, 886 x 1920: for the App Store, five scenes in under 30 seconds.

None has sound, so nothing needs a license. Add music in the app you post from, using its business-safe library.
Titles, colors, order and cuts are in `edit/cut.json`. They point at named moments (`recipe-0.5` is half a second
before the tap on the recipe), so a new recording drops in without new numbers.

To try the edit without a Mac: `python3 video/edit/standin.py /tmp/standin`, then `edit.py /tmp/standin`. Those are
gray boxes marked STAND-IN. Never post them.

## App Store

What Apple asks of previews, checked December 29, 2026
([specs](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications),
[guidelines](https://developer.apple.com/app-store/review/guidelines/#performance)): 15 to 30 seconds, up to 500 MB,
up to 30 frames a second, only footage of the app itself with captions over it, no prices, and nothing that isn't in
the version submitted. Its cover is the frame at 5 seconds unless you pick another in App Store Connect.

The 1.0 screenshots, all 1320 x 2868, in `stills`:

| # | Screen | File |
| --- | --- | --- |
| 1 | Today on a gym day | `s01-today-now.png` |
| 2 | A commute block with departures | By hand: live times need your 511 key |
| 3 | Month | `month.png` |
| 4 | Mid-workout | `s10-workout.png` |
| 5 | Food | `s05-food-today.png` |
| 6 | Lock Screen | By hand |

The other stills are for the social kit.

## How it works

`DailyFilm/FilmTests.swift` has one UI test per clip. `film.py` starts recording when a test says it's ready and
notes when each tap lands. `DAILY_DEMO` picks the made-up day (`Daily/App/DemoMode.swift`); that code and the touch
dots exist only in Simulator debug builds. If a button is renamed, the clip that uses it stops with the name of what
it couldn't find, and the others still get filmed.
