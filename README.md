# DeskHUD

![DeskHUD on the desktop](docs/preview.png)

Retro-futuristic widgets for the macOS desktop. They sit above your wallpaper and below your windows, show on every Space and add no Dock icon. **You choose which ones to install, and whether they speak English or Spanish:**

| Widget | What it shows |
|---|---|
| **System** | Dials for CPU, memory and disk, a 60-second CPU oscilloscope, network as a wave (down and up) and battery |
| **My apps** | The projects in any folder you choose, sorted by activity: stack, git branch, uncommitted changes and the last 14 days |
| **Training** | Your Strava data: the week by day and sport, km per week, the pace of your latest runs and km this year |
| **Claude** | What's left of your Claude plan (5-hour session and week) and when it resets |
| **Calendar** | A month with Apple Calendar, TimeTree, Strava and any calendar you add from a link, and the selected day's events |
| **Weather** | Now, the next hours and the next 5 days for any city (no account) |
| **Reminders** | Your pending Apple Reminders — overdue and today first; tick them off from the widget |
| **Focus** | A Pomodoro timer with breaks, and how many blocks and minutes you've focused today |
| **Clock** | Your local time plus the time in the other cities you add |
| **Countdown** | The days left to the dates you add: trips, birthdays, deadlines |
| **Notes** | A quick scratchpad on your desktop that saves itself |
| **Currency** | Live exchange rates from one base currency (no account) |
| **Habits** | Tick off your daily habits and keep the streak going |

## Install

**Option A: one line in Terminal**
```bash
curl -fsSL https://raw.githubusercontent.com/aduenasg/deskhud/main/install.sh | bash
```

**Option B: download the folder.** On GitHub click *Code → Download ZIP*, unzip it and double-click **`Install DeskHUD.command`**. If macOS won't open it, right-click it → *Open*. You can also run `./install.sh` in Terminal.

The installer:
1. Asks for the **widget language** (English or Español).
2. Asks **which widgets you want**, in a dialog with one item per widget.
3. If you pick *My apps*, asks for **your projects folder**. It can be any folder, and you can change it later from the widget.
4. If you pick *Claude*, asks for permission to connect it to Claude Code (see below for what that does).
5. Builds the app on your Mac, installs it in `~/Applications` and makes it **start at login**.

Run the installer again to change widgets or language. Your widget positions and sizes are kept.

**Requirements:** macOS 13 Ventura or later and Apple's command line tools. If they are missing, the installer opens their install: accept it and run the installer again. **Xcode is not needed.**

### Install without dialogs (scripts, several Macs)
```bash
./install.sh --widgets system,projects,calendar,weather,focus --language en --projects ~/Code --claude-statusline yes --yes
./install.sh --reinstall      # rebuild with the choices you already had
./install.sh --help
```
The widgets are `system`, `projects`, `training`, `claude`, `calendar`, `weather`, `reminders`, `focus`, `clock`, `countdown`, `notes`, `currency` and `habits`, and the languages are `en` and `es`. Pass only the ones you want. With `--yes`, Claude Code's settings are only touched if you pass `--claude-statusline yes`.

## Uninstall
```bash
"$HOME/Library/Application Support/DeskHUD/uninstall.sh"
```
You can also run `./uninstall.sh` from the source folder. It removes the app, its login item and its settings, and puts Claude Code's status line back as it was. It asks before deleting your Strava and TimeTree connections.

## Using the widgets
- **Choose which widgets show:** click the **DeskHUD icon in the menu bar** (top-right of the screen) and tick the widgets you want. They appear and disappear right away, and the choice is remembered. This is also how you bring a widget back after removing it — no need to reinstall.
- **Move:** drag a widget from anywhere. Its position is remembered.
- **Resize:** hover a widget and marks appear in its **four corners**. Drag any corner outwards to make it bigger or inwards to make it smaller, from 70 % to 220 %. The opposite corner stays put and the proportions are kept.
- **Right-click** (or two-finger click): size, opacity, lock position and size, **Remove this widget** (takes just that one off the desktop; add it back from the menu-bar icon), plus each widget's own options.

## Widgets

### System
Updated every second:
- **CPU, memory and disk:** 36-segment dials that light up green, amber or red with the load.
- **CPU over the last 60 s:** a chart with the average and peak; hover it to see each second's value.
- **Network:** download goes up and upload goes down.
- **Battery:** hidden on Macs without one.

### My apps
Each subfolder of the chosen folder is a project:
- **Stack** detected: Swift, Vite, Node, Next.js, Python and HTML.
- **Git:** branch, `●N` uncommitted changes and `↑N` unpushed commits.
- **Activity:** when it last changed, and one LED for each of the last 14 days.
- **Clicks:** click → opens in VS Code · ⌥-click → Finder.

**Change the folder** any time with the folder button in the header, or right-click → *Change folder…*. In that dialog, ⌘⇧G lets you type any path. The folder is rescanned every minute. Changes inside `node_modules`, `.venv`, `.git` and `build` don't count as activity.

### Training (Strava)
Weeks run Monday to Sunday, in your Mac's time zone. Updated every 15 minutes.

**Connect Strava (once):**
1. Go to <https://www.strava.com/settings/api> and create an application: name *DeskHUD*, website `http://localhost` and **Authorization Callback Domain** `localhost`.
2. In the widget, click **Connect to Strava** and paste the *Client ID* and *Client Secret*.
3. Authorize it in your browser.

The tokens stay on your Mac, in `~/Library/Application Support/DeskHUD/strava.json` (readable only by your user), and refresh themselves.

### Claude
Shows how much is left in the **5-hour session** and the **week** of your Claude plan (Pro or Max), and when each one resets.

Claude Code only gives this data to its **status line**. If you allow it, the installer makes the status line go first through a small script, `~/.claude/deskhud-statusline.sh`, that:
- **Saves only** the percentages and reset times to `~/Library/Application Support/DeskHUD/claude-limits.json`.
- **Then shows your usual status line**, if you had one.

Nothing else is stored or sent. The data updates while you use Claude Code, and the widget shows when it was last read.

### Calendar
A month view where each source has its own dot, and a list of the selected day's events. Click a day to see it, use ‹ › to change month and **HOY/TODAY** to come back. Click an event to open it (Calendar, TimeTree or Strava).

The chips at the top are the sources. Click one to **connect** it if it isn't yet, or to **show/hide** it:
- **Apple:** the calendars in the Calendar app (iCloud, Google, Exchange, subscriptions…). macOS asks for Calendar access the first time. Choose which ones show with right-click → *Apple calendars*.
- **TimeTree:** TimeTree has no public API or calendar feed, so DeskHUD signs in with your TimeTree email and password the same way timetreeapp.com does (unofficial: it may break if TimeTree changes its website). The password is kept in your **Keychain** and only sent to TimeTree; the session goes in `~/Library/Application Support/DeskHUD/timetree.json`. Refreshed every 15 minutes.
- **Strava:** your activities, using the same connection as the Training widget.

- **Your own calendars:** click **＋** (or right-click → *Add a calendar…*) and paste any iCal / webcal link (`webcal://…` or `https://….ics`). Google Calendar, Outlook, iCloud, sports clubs, schools… usually offer one as *Subscribe*, *Share* or *Export to iCal*. Give it a name and a color; add as many as you want. Right-click its chip to edit or remove it. They refresh every 15 minutes, and the widget grows when the chips need another row.

Right-click → *Disconnect TimeTree* to remove the login.

### Weather
Now, the next hours and the next 5 days for the city you choose. Shows temperature, how it feels, wind, humidity, and the chance of rain. The day rows have a bar comparing each day's temperature range against the week's.

Click the **search icon** (or right-click → *Change city…*) and type a city. Data comes from [Open-Meteo](https://open-meteo.com) — free, no account or key. Only the chosen city's coordinates are sent. Refreshed every 20 minutes.

### Reminders
Your pending reminders from the **Reminders app**, with the overdue and today's ones first, each with its list and colour. The first time, click **Allow access** so macOS lets DeskHUD read Reminders.

- **Tick one off:** click its circle — it crosses out and is marked done.
- **Add one:** click **＋** (no date, today or tomorrow).
- **Double-click** a reminder, or click *+N more*, to open the Reminders app.

### Focus
A **Pomodoro** timer: focus blocks with short breaks, and a long break every 4 blocks. It counts the blocks and minutes you've focused today (resets at midnight).

- Click the **ring** (or the play button) to start or pause.
- Buttons to **restart** the block or **skip** to the next one.
- Right-click → *Block length* to choose 15, 25, 45 or 50 minutes.
- When a block ends it plays a sound and shows a notification.

### Clock
Your local time, big, with the date, plus the time in the other cities you add. Each city shows how many hours it is ahead or behind you, a day/night dot, and a note when it's already *tomorrow* or still *yesterday* there.

Click **＋** (or right-click → *Add a city…*) to add one; right-click a city to remove it. The widget grows with the number of cities.

### Countdown
The days left to the dates you add — a trip, a birthday, a deadline — sorted by how soon they are, each with its own colour. Past dates show how long ago they were.

Click **＋** to add one (name, date and colour); click a row to edit or remove it.

### Notes
A quick scratchpad that lives on your desktop and **saves itself** as you type. Click into it and write; the trash button clears it. Nothing leaves your Mac.

### Currency
Live exchange rates from one base currency. Shows, for example, what **1 EUR** is worth in the currencies you pick.

- **＋** adds a currency; right-click one to remove it; *change* (or right-click → *Change base currency…*) sets the base.
- Rates come from [Frankfurter](https://www.frankfurter.app) (European Central Bank reference rates) — free, no account or key. Refreshed hourly; the ECB updates them on weekdays.

### Habits
Tick off your daily habits and keep the streak. Each habit shows a circle to mark today done, the current **streak** 🔥, and an LED for each of the last 10 days.

Click **＋** to add a habit (name and colour); right-click one to edit or remove it. Everything stays on your Mac.

## License
[MIT](LICENSE) © 2026 aduenasg

## Privacy
Everything stays on your Mac. DeskHUD only goes online for the widgets that need it, and only if you use them: the **Strava** API (Training, and Strava in Calendar), **TimeTree** and the **calendar links** you add (Calendar), **Open-Meteo** for the Weather widget (only the chosen city's coordinates are sent), and **Frankfurter** for the Currency widget (only the currency codes). The Reminders, Focus, Clock, Countdown, Notes and Habits widgets never go online. Nothing identifies you, and nothing is sent to DeskHUD itself.

## Development
```bash
./scripts/build.sh                        # build → build/DeskHUD.app
./scripts/install.sh                      # reinstall with your current choices, no questions
.build/debug/DeskHUD --snapshot out.png  # preview with sample data, no windows
.build/debug/DeskHUD -DeskHUD.language es --snapshot out.png   # same, in Spanish
.build/debug/DeskHUD --test-resize /tmp  # automatic resize test
```

```
Sources/DeskHUD/
├── main.swift, AppDelegate.swift   startup and the chosen widgets
├── Config.swift                    widgets, language (L("English", "Español")) and projects folder
├── DesktopPanel.swift              desktop-pinned window, corner resizing and menu
├── Metrics/  MetricsStore.swift    CPU, memory, disk, network and battery
├── Projects/                       project and git scanning
├── Strava/                         OAuth (localhost:8723), activities and stats
├── Claude/                         plan limits
├── Calendar/                       Apple Calendar (EventKit), TimeTree, Strava and iCal-link events
├── Weather/                        forecast from Open-Meteo
├── Reminders/                      Apple Reminders (EventKit)
├── Focus/                          Pomodoro timer
├── Clock/                          local time and world clock
├── Countdown/                      days left to your dates
├── Notes/                          desktop scratchpad
├── Currency/                       exchange rates from Frankfurter
├── Habits/                         daily habit tracker
└── Views/                          widgets, Theme (style), ChartKit and SystemHUD (charts)
```

---

**Español:** el instalador te deja elegir los widgets en español. Instálalo con cualquiera de las dos opciones de arriba y, cuando te pregunte el idioma, elige *Español*.
