"""Blog posts for the Daily site. Newest first. `html` is the article body (h2/h3/p/ul/table)."""

POSTS = [
    {
        "slug": "plan-your-day-around-your-commute",
        "title": "How to plan your day around your commute",
        "dek": "Work backwards from the train, the shuttle or the traffic, and the rest of the day falls into place.",
        "date": "2026-10-26", "minutes": 6,
        "keywords": ["commute planning", "leave-by time", "day planner", "time blocking", "commuter"],
        "tldr": "Treat your commute as the fixed point of the day. Work out a leave-by time from the departure, "
                "add walking and buffer, then plan the morning backwards and the evening forwards from it.",
        "howto": {"name": "Plan a workday around a commute", "steps": [
            ("Pick the fixed departure", "Choose the train, shuttle or traffic window you need to make."),
            ("Add the walk and a buffer", "Subtract the walk to the stop and a few minutes of slack to get a leave-by time."),
            ("Plan the morning backwards", "Count back from leave-by for getting ready, breakfast and wake-up."),
            ("Plan the evening forwards", "Start from the train home: gym, dinner, wind-down and bedtime."),
            ("Give each kind of day its own plan", "Shuttle days, train days and home days each get their own timeline.")]},
        "faq": [
            ("What's a leave-by time?", "The latest moment you can walk out the door and still make your train, "
             "shuttle or start time, including the walk to the stop and a small buffer."),
            ("How much buffer should I add?", "Five minutes covers most walks to a stop. Add more when missing the "
             "departure costs a lot, like a shuttle that runs once."),
        ],
        "html": """
<p>Most day plans start with the first meeting. If you commute, that's the wrong anchor. The meeting can slide; the 7:45 shuttle can't. When the departure is fixed, everything else in the day is easier to plan if you build around it.</p>

<h2>1. Start with the departure, not the alarm</h2>
<p>Write down the thing you can't move: the train you need, the shuttle's pickup time, or the hour when traffic gets bad. That's the anchor. If you take different routes on different days, you have more than one anchor, and that's fine. You'll make one plan per kind of day.</p>

<h2>2. Turn it into a leave-by time</h2>
<p>A leave-by time is the departure minus everything between your door and your seat: the walk to the stop, the wait for a light, and a small buffer. For a 7:45 shuttle with a 10-minute walk, the leave-by is 7:30 with a five-minute buffer, or 7:35 if you like to cut it close.</p>
<ul>
  <li><b>Driving:</b> drive time plus parking and walking in, counted back from when you want to be at your desk.</li>
  <li><b>Train:</b> the walk to your station, counted back from the train. Then the last mile at the other end.</li>
  <li><b>Bus or bike:</b> door-to-door time plus a buffer for the days the bus is early or it's raining.</li>
</ul>

<h2>3. Plan the morning backwards</h2>
<p>From the leave-by time, count back what has to happen before you go: getting dressed, breakfast, packing lunch, maybe a short workout. The time you land on is when you need to wake up. If that number is unpleasant, you've learned something useful: change the train, not your willpower.</p>

<h2>4. Plan the evening forwards</h2>
<p>The trip home is the second anchor. On a gym day, it might be "leave work at 3, train, then the 5:19 home." On a normal day it's the 4:00 shuttle. From there, lay out dinner, the time you stop working for real, and bedtime. An evening plan that starts from when you actually get home is one you'll keep.</p>

<h2>5. Give each kind of day its own plan</h2>
<p>Commuters rarely have one kind of day. A typical week might be two shuttle days, two gym days with an early exit, and a day at home. Make a short template for each, then put them on the week. Changing one Tuesday becomes a single tap instead of a rewrite.</p>

<h2>6. Let the calendar fit around it</h2>
<p>Once the commute is in place, meetings drop into the gaps. The useful habit is checking whether a late meeting runs into your leave-by time before you accept it, not when you're already late.</p>

<h2>How Daily does this for you</h2>
<p>Daily is built around this idea. You tell it once how you get to work (drive, shuttle, train, bus, bike or home), with your ride and walking times. It builds a timeline for each kind of day, works out leave-by times and reminds you before it's time to go. Caltrain riders get live departures from 511.org. Your Apple Calendar events sit in the same timeline, and Daily warns you when a meeting clashes with the time you need to leave.</p>
""",
    },
    {
        "slug": "time-blocking-for-commuters",
        "title": "Time blocking when half your day is in transit",
        "dek": "Classic time blocking assumes you sit at one desk all day. Here's a version that works when you don't.",
        "date": "2026-10-24", "minutes": 5,
        "keywords": ["time blocking", "time blocking app", "day planner", "commute", "productivity"],
        "tldr": "Block the day in three layers: fixed travel first, then commitments, then flexible work. "
                "Keep blocks for meals, training and winding down, and use transit time on purpose.",
        "html": """
<p>Time blocking means giving every part of the day a job before the day starts. It works. But most guides are written for someone who sits down at 9 and stands up at 5. If you spend 90 minutes a day on trains and shuttles, those guides leave the hardest part of the day blank.</p>

<h2>Block in three layers</h2>
<h3>Layer 1: travel and fixed times</h3>
<p>Put down the parts of the day that won't move: departures, the walk to the station, school pickup, the gym class that starts on the hour. These go in first because everything else bends around them.</p>
<h3>Layer 2: commitments</h3>
<p>Next come meetings and plans with other people. Pull them in from your calendar rather than retyping them, so the two never disagree.</p>
<h3>Layer 3: flexible work</h3>
<p>Whatever's left is where focused work goes. Short gaps get small tasks; any stretch over 50 minutes gets one deep-work block. A Pomodoro timer (25 minutes on, 5 off) helps you actually use it.</p>

<h2>Don't forget the blocks nobody schedules</h2>
<p>Lunch, the walk to the gym, dinner and winding down aren't meetings, so they never show up in a calendar, and they're the first things a busy day eats. Give them blocks too. A day plan with meals and sleep in it is a plan for a person, not just a job.</p>

<h2>Decide what transit time is for</h2>
<p>A 35-minute ride is a block. Decide in advance what it's for: reading, a call, planning tomorrow or nothing at all. The decision matters more than the choice.</p>

<h2>Review once, at the end of the day</h2>
<p>Check off what happened and move what didn't. Two minutes is enough. The point isn't a perfect score; it's a plan for tomorrow that reflects how today really went.</p>

<h2>Time blocking in Daily</h2>
<p>Daily builds the first layer for you from your commute and routine, pulls in your Apple Calendar for the second, and leaves the gaps visible for the third. Blocks you finish fold away so the rest of the day stays readable, and the focus timer lives on the Lock Screen while it runs.</p>
""",
    },
    {
        "slug": "one-planner-instead-of-five-apps",
        "title": "One planner instead of five apps",
        "dek": "A calendar, a habit tracker, a gym log, a food tracker and a to-do list each know a fifth of your day. That's the problem.",
        "date": "2026-10-22", "minutes": 5,
        "keywords": ["all in one planner app", "daily planner app", "habit tracker", "gym tracker", "meal tracker"],
        "tldr": "Separate apps can't see each other, so none of them can tell you whether today actually works. "
                "A single timeline can: it knows the gym clashes with the late meeting and that dinner needs groceries.",
        "html": """
<p>Count the apps you open to run an ordinary day. A calendar for meetings, a transit app for the train, a notes app or tracker for workouts, something for calories or protein, a habit tracker, maybe a journal. Each is good at its job. None of them knows about the others.</p>

<h2>What gets lost between apps</h2>
<ul>
  <li><b>Conflicts.</b> The calendar doesn't know you leave work at 3 on gym days, so it happily accepts a 3:30 meeting.</li>
  <li><b>Context.</b> The food tracker doesn't know you trained today and need more protein.</li>
  <li><b>Momentum.</b> Five streaks in five apps is five things to keep up. Most people drop four of them.</li>
  <li><b>Attention.</b> Every switch costs a few seconds and a little focus. Across a day, that adds up.</li>
</ul>

<h2>What one timeline gives you</h2>
<p>Put the day in one place and it becomes something you can check. Does the commute leave time for the gym? Is there a gap for lunch? Will the late meeting make you miss the train? When it's all on one line, you can see the answer.</p>

<h2>What to look for</h2>
<table>
<tr><th>Need</th><th>What the planner should do</th></tr>
<tr><td>Getting to work</td><td>Know your route and tell you when to leave</td></tr>
<tr><td>Meetings</td><td>Read your existing calendar, not replace it</td></tr>
<tr><td>Training</td><td>Log sets and suggest the next weight</td></tr>
<tr><td>Food</td><td>Make logging fast enough to actually do it</td></tr>
<tr><td>Habits</td><td>One score for the day, not five streaks</td></tr>
</table>

<h2>Where Daily fits</h2>
<p>Daily puts your commute, Apple Calendar, workouts, meals, focus time and a daily check-in on one timeline, on iPhone and Mac. It keeps your calendar where it is and reads from it. And it scores the whole day instead of each habit separately, with a hint for the next easy point.</p>
<p>It isn't for everyone: it's iPhone and Mac only, and it's built for one person's day, not a team's tasks.</p>
""",
    },
    {
        "slug": "caltrain-commute-planner",
        "title": "Planning a Caltrain commute with live times",
        "dek": "Pick the right train, know when to leave, and get warned when it's running late.",
        "date": "2026-10-20", "minutes": 4,
        "keywords": ["Caltrain", "Caltrain app", "Bay Area commute", "511", "commute planner"],
        "tldr": "Save your usual trains, set a leave-by time from your walk to the station, and use live 511.org "
                "departures on the day so a late train changes your plan before you're on the platform.",
        "html": """
<p>Caltrain commuting is predictable until it isn't. The timetable tells you which trains exist; it doesn't tell you that today's is eight minutes late, or that the meeting you just accepted runs into your train home.</p>

<h2>Save the trains you actually take</h2>
<p>Most riders use three or four trains in each direction. Save those instead of scrolling the whole timetable. Then the question each morning is just "which of my trains," not "which train."</p>

<h2>Set a leave-by time, not just a departure</h2>
<p>The departure is when the train leaves; the leave-by time is when you have to. Subtract your walk to the station and a couple of minutes on the platform. Do the same at the other end for the last mile, whether that's a walk, a bike or a company shuttle.</p>

<h2>Check live times before you go</h2>
<p>511.org publishes real-time Caltrain predictions. Checking them at your leave-by time, not on the platform, is the difference between a relaxed walk and a sprint.</p>

<h2>Plan the trip home on gym days</h2>
<p>If you train near work, your train home leaves from a different station at a different time. Plan that day separately, with the gym in it, so the evening doesn't depend on remembering it.</p>

<h2>In Daily</h2>
<p>Daily keeps your usual trains for each direction, works out leave-by times from your walk and ride, and shows live departures from 511.org on the commute block. Gym days can end at a different station. If a calendar event runs into the time you need to leave, the block says so.</p>
""",
    },
    {
        "slug": "progressive-overload-simple-rule",
        "title": "Progressive overload with one simple rule",
        "dek": "You don't need a spreadsheet to get stronger. You need a rule you'll follow every session.",
        "date": "2026-10-18", "minutes": 5,
        "keywords": ["progressive overload", "gym tracker app", "double progression", "strength training", "workout log"],
        "tldr": "Use double progression: pick a rep range (8–10), add a rep each session until every set hits the top, "
                "then add weight (5 lb, or 2.5 lb on light lifts) and start again at the bottom.",
        "faq": [
            ("How much weight should I add?", "5 lb is a good step for most lifts. For light dumbbell work under "
             "50 lb, 2.5 lb keeps the jump from wiping out your reps."),
            ("What if my reps drop?", "Stay at the same weight until you're back in the range. A bad day isn't a "
             "reason to go lighter right away."),
        ],
        "html": """
<p>Progressive overload just means doing a little more over time. The hard part isn't understanding it; it's deciding, in the middle of a session, what "a little more" means today. A rule removes the decision.</p>

<h2>The rule: double progression</h2>
<ol>
  <li>Pick a rep range for the exercise, like 8 to 10.</li>
  <li>Each session, try to add one rep to your sets at the same weight.</li>
  <li>When every set reaches the top of the range (10), add weight next time: 5 lb, or 2.5 lb if the weight is under 50 lb.</li>
  <li>With the new weight, your reps drop back toward 8. Build them up again.</li>
  <li>If you fall below 8, hold the weight until you're back in range.</li>
</ol>

<h2>Why it works</h2>
<p>You're always progressing on one of two dials, reps or weight, and you only turn the weight dial when you've earned it. That keeps jumps small enough to recover from and frequent enough to see.</p>

<h2>What to track</h2>
<p>For each exercise: the weight and the reps for each set. That's it. The rule needs last session's numbers and nothing else.</p>

<h2>Count the week, not just the session</h2>
<p>Strength comes from consistency. Pick a number of sessions per week that counts as a good week, three for most people, and keep a streak of good weeks rather than good days.</p>

<h2>In Daily</h2>
<p>Daily's gym log uses exactly this rule. It shows each exercise's target from your last session: +5 lb (or +2.5 under 50 lb) once all sets hit 10, otherwise +1 rep, and hold below 8. It estimates calories burned from the session length and your body weight, and counts gym weeks toward a weekly streak. With Daily Pro, you can ask the coach for a workout that fits the time and equipment you have, then start it.</p>
""",
    },
    {
        "slug": "leftover-chaining-cook-once",
        "title": "Leftover chaining: cook once, eat three different dinners",
        "dek": "Batch cooking without eating the same thing four nights in a row.",
        "date": "2026-10-16", "minutes": 5,
        "keywords": ["meal planning", "leftovers", "meal prep", "fridge inventory", "grocery list"],
        "tldr": "Cook a flexible base early in the week (roast chicken, rice, beans), then turn what's left into a "
                "different dish each night. Shop for the gaps, not the whole recipe.",
        "howto": {"name": "Plan a leftover chain", "steps": [
            ("Check what you have", "List what's in the fridge, freezer and pantry, and what needs using first."),
            ("Pick a base", "Cook something that changes shape well, like roast chicken, rice or a pot of beans."),
            ("Plan the transformations", "Turn the base into a different dish each night: tacos, fried rice, soup."),
            ("Shop for the gaps", "Buy only what the chain needs that you don't already have.")]},
        "html": """
<p>Meal prep has a reputation problem: Sunday cooking, five identical boxes, and by Wednesday nobody wants to open the fridge. Leftover chaining keeps the time savings and drops the repetition.</p>

<h2>The idea</h2>
<p>Cook one versatile base early in the week. Each night after, turn the leftovers into a new dish with a few fresh ingredients. One roast chicken on Monday becomes chicken tacos Tuesday, fried rice Wednesday and soup from the carcass Thursday.</p>

<h2>Good bases</h2>
<ul>
  <li><b>Roast chicken:</b> tacos, salads, fried rice, soup.</li>
  <li><b>A big pot of rice:</b> fried rice, burrito bowls, rice pudding.</li>
  <li><b>Beans or lentils:</b> chili, soup, smashed on toast.</li>
  <li><b>Roasted vegetables:</b> pasta, frittata, blended into soup.</li>
</ul>

<h2>Start from what's already in the fridge</h2>
<p>The cheapest groceries are the ones you already bought. Before planning, list what you have and what needs using first. Let the half bag of spinach decide Wednesday.</p>

<h2>Shop for the gaps</h2>
<p>Once the chain is planned, the shopping list is just the difference between what it needs and what you have. That list is usually short.</p>

<h2>In Daily</h2>
<p>Daily keeps a kitchen list of what's in your fridge, freezer and pantry, with use-by dates it guesses for you, sorted by what needs using first. With Daily Pro, you can snap the fridge to fill the list, get dinner ideas from what's there, or plan a leftover chain for the week. Daily saves the recipes, puts the dinners on your plan and adds only the missing groceries to your list.</p>
""",
    },
    {
        "slug": "choosing-a-daily-planner-app",
        "title": "How to choose a daily planner app in 2026",
        "dek": "Calendar, to-do list, habit tracker or day planner? A plain checklist for picking the right kind.",
        "date": "2026-10-14", "minutes": 6,
        "keywords": ["best daily planner app", "day planner app iPhone", "planner app", "productivity app", "habit tracker"],
        "tldr": "Pick by the shape of your day. Task-heavy jobs need a to-do app; meeting-heavy jobs live in a "
                "calendar. If your day has a commute, workouts and meals to fit around work, you want a day planner "
                "that puts all of it on one timeline.",
        "html": """
<p>"Planner app" covers very different tools. Picking the right one starts with what your days actually look like, not with feature lists.</p>

<h2>The four kinds</h2>
<div class="tablewrap"><table>
<tr><th>Kind</th><th>Best at</th><th>Misses</th></tr>
<tr><td>Calendar</td><td>Meetings and events with other people</td><td>Everything nobody invites you to: travel, meals, training</td></tr>
<tr><td>To-do list</td><td>Lots of tasks with due dates</td><td>When in the day you'll do them</td></tr>
<tr><td>Habit tracker</td><td>Streaks for single behaviors</td><td>How habits fit into a real day</td></tr>
<tr><td>Day planner</td><td>The whole day as a timeline</td><td>Large task backlogs and team work</td></tr>
</table></div>

<h2>A checklist</h2>
<ul>
  <li><b>Does it read your existing calendar?</b> Retyping meetings is how plans drift apart.</li>
  <li><b>Does it know about travel?</b> If you commute, a plan without leave-by times will be wrong by 8 a.m.</li>
  <li><b>Is logging fast?</b> If recording a meal or a workout takes more than a few seconds, you'll stop.</li>
  <li><b>Can you see it without opening it?</b> Widgets and the Lock Screen matter more than any screen inside the app.</li>
  <li><b>Does it work on all your devices?</b> Check that your phone and computer stay in sync.</li>
  <li><b>What does it do with your data?</b> Look for no-account options, clear AI disclosures and a readable privacy policy.</li>
  <li><b>What does it cost after the trial?</b> Know the yearly price before you rely on it.</li>
</ul>

<h2>Where Daily fits</h2>
<p>Daily is a day planner. It's a good fit if your day has fixed travel, a gym habit and meals to plan around work, and you use an iPhone and a Mac. It reads Apple Calendar, works out when to leave, logs workouts and meals, and shows what's next on the Lock Screen, widgets and the Mac menu bar. There's no account. It's free, with Daily Pro (${yearly} a year after a 7-day trial, or ${monthly} a month) adding AI features like meal estimates from a photo, voice planning and a gym coach.</p>
<p>It's not the right tool for managing a big task backlog, working with a team, or Android.</p>
""".replace("${yearly}", "$49.99").replace("${monthly}", "$9.99"),
    },
]
