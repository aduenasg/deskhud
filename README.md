# DeskHUD

![DeskHUD on the desktop](docs/preview.png)

Retro-futuristic widgets for the macOS desktop. They sit above your wallpaper and below your windows, show on every Space and add no Dock icon. **You choose which ones to install, and whether they speak English or Spanish:**

| Widget | What it shows |
|---|---|
| **System** | Dials for CPU, memory and disk, a 60-second CPU oscilloscope, network as a wave (down and up) and battery |
| **My apps** | The projects in any folder you choose, sorted by activity: stack, git branch, uncommitted changes and the last 14 days |
| **Training** | Your Strava data: the week by day and sport, km per week, the pace of your latest runs and km this year |
| **Claude** | What's left of your Claude plan (5-hour session and week) and when it resets |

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
./install.sh --widgets system,projects,training,claude --language en --projects ~/Code --claude-statusline yes --yes
./install.sh --reinstall      # rebuild with the choices you already had
./install.sh --help
```
The widgets are `system`, `projects`, `training` and `claude`, and the languages are `en` and `es`. With `--yes`, Claude Code's settings are only touched if you pass `--claude-statusline yes`.

## Uninstall
```bash
"$HOME/Library/Application Support/DeskHUD/uninstall.sh"
```
You can also run `./uninstall.sh` from the source folder. It removes the app, its login item and its settings, and puts Claude Code's status line back as it was. It asks before deleting your Strava connection.

## Using the widgets
- **Move:** drag a widget from anywhere. Its position is remembered.
- **Resize:** hover a widget and marks appear in its **four corners**. Drag any corner outwards to make it bigger or inwards to make it smaller, from 70 % to 220 %. The opposite corner stays put and the proportions are kept.
- **Right-click** (or two-finger click): size, opacity, lock position and size, plus each widget's own options.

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

## License
[MIT](LICENSE) © 2026 aduenasg

## Privacy
Everything stays on your Mac. DeskHUD only goes online to talk to the Strava API, and only if you connect the Training widget.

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
└── Views/                          widgets, Theme (style), ChartKit and SystemHUD (charts)
```

---

**Español:** el instalador te deja elegir los widgets en español. Instálalo con cualquiera de las dos opciones de arriba y, cuando te pregunte el idioma, elige *Español*.
