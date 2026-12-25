#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
#  DeskHUD · installer
#
#  Pick the widgets you want on your desktop and their language, build the app
#  on your Mac and have it start at login. Run it again to change your choice
#  (widget positions and sizes are kept).
#
#  Usage:
#    ./install.sh                     asks with native macOS dialogs
#    ./install.sh --widgets system,claude --language en --projects ~/Code --yes
#    ./install.sh --reinstall         rebuild with the choices you already had
#
#  Widgets:   system (CPU, memory, disk, network) · projects (your projects folder)
#             training (Strava) · claude (what's left of your Claude plan)
#             calendar (Apple Calendar, TimeTree, Strava and any iCal link in one month)
#             weather (now and the next days) · reminders (Apple Reminders) · focus (Pomodoro timer)
#             clock (local time and other cities) · countdown (days left to your dates)
#             notes (a quick note) · currency (live exchange rates) · habits (daily habit tracker)
#  Languages: en (English) · es (Español)
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

REPO="${DESKHUD_REPO:-aduenasg/deskhud}"     # GitHub user/repo (for the curl install)
BRANCH="${DESKHUD_BRANCH:-main}"
DOMAIN="com.deskhud.widget"
LABEL="com.deskhud.widget"
APP_DEST="$HOME/Applications/DeskHUD.app"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
SUPPORT="$HOME/Library/Application Support/DeskHUD"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
ALL_IDS="system projects training claude calendar weather reminders focus clock countdown notes currency habits"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# ── Arguments ────────────────────────────────────────────────────────────────
WIDGETS="${DESKHUD_WIDGETS:-}"
LANG_CHOICE="${DESKHUD_LANGUAGE:-}"
PROJECTS_DIR="${DESKHUD_PROJECTS_DIR:-}"
CLAUDE_HOOK="${DESKHUD_CLAUDE_STATUSLINE:-}"   # yes | no
ASSUME_YES=0
REINSTALL=0
while [ $# -gt 0 ]; do
  case "$1" in
    --widgets)   WIDGETS="$2"; shift 2 ;;
    --language)  LANG_CHOICE="$2"; shift 2 ;;
    --projects)  PROJECTS_DIR="$2"; shift 2 ;;
    --claude-statusline) CLAUDE_HOOK="$2"; shift 2 ;;
    --yes|-y)    ASSUME_YES=1; shift ;;
    --reinstall) REINSTALL=1; shift ;;
    -h|--help)   sed -n '2,18p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)" >&2; exit 1 ;;
  esac
done

# ── Migration from MacPulse (the old name): move settings and data, never read them ──
OLD_DOMAIN="${DESKHUD_OLD_DOMAIN:-com.macpulse.widget}"
OLD_SUPPORT="${DESKHUD_OLD_SUPPORT:-$HOME/Library/Application Support/MacPulse}"
MIGRATED=0
migrate_from_macpulse() {
  # Settings: copy them (keys renamed MacPulse.* → DeskHUD.*) only if DeskHUD has none yet
  if defaults read "$OLD_DOMAIN" >/dev/null 2>&1; then
    if ! defaults read "$DOMAIN" >/dev/null 2>&1; then
      defaults export "$OLD_DOMAIN" - | sed 's#<key>MacPulse#<key>DeskHUD#' | defaults import "$DOMAIN" - || return 1
    fi
    defaults read "$DOMAIN" >/dev/null 2>&1 || return 1     # keep the old settings unless the copy worked
    defaults delete "$OLD_DOMAIN" >/dev/null 2>&1 || true
    MIGRATED=1
  fi
  # Data (Strava connection, Claude limits): move whatever DeskHUD doesn't have yet
  if [ -d "$OLD_SUPPORT" ]; then
    mkdir -p "$SUPPORT"
    for f in "$OLD_SUPPORT"/* "$OLD_SUPPORT"/.[!.]*; do
      [ -e "$f" ] || continue
      [ -e "$SUPPORT/$(basename "$f")" ] || mv "$f" "$SUPPORT/"
    done
    rm -rf "$OLD_SUPPORT/scripts" "$OLD_SUPPORT/uninstall.sh" "$OLD_SUPPORT/claude-limits.json"
    rmdir "$OLD_SUPPORT" 2>/dev/null || true                # anything left over is kept, never deleted
    MIGRATED=1
  fi
  # Old app and login item
  if [ -e "$HOME/Library/LaunchAgents/com.macpulse.widget.plist" ] || [ -d "$HOME/Applications/MacPulse.app" ]; then
    launchctl bootout "gui/$(id -u)/com.macpulse.widget" 2>/dev/null || true
    pkill -x MacPulse 2>/dev/null || true
    rm -f "$HOME/Library/LaunchAgents/com.macpulse.widget.plist"; rm -rf "$HOME/Applications/MacPulse.app"
    MIGRATED=1
  fi
}
[ "${DESKHUD_MIGRATE_ONLY:-0}" = 1 ] || migrate_from_macpulse || echo "  ! MacPulse settings could not be copied; they were left as they were." >&2

# ── Language (asked first, so everything after it is in that language) ──────
PREV_LANG="$(defaults read "$DOMAIN" DeskHUD.language 2>/dev/null || true)"
SYS_LANG="$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",' | cut -c1-2)"
DEFAULT_LANG="${PREV_LANG:-$( [ "$SYS_LANG" = "es" ] && echo es || echo en )}"
have_gui() { [ "$ASSUME_YES" -eq 0 ] && osascript -e 'return 1' >/dev/null 2>&1; }

if [ -z "$LANG_CHOICE" ] && { [ "$REINSTALL" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; }; then LANG_CHOICE="$DEFAULT_LANG"; fi
if [ -z "$LANG_CHOICE" ]; then
  if have_gui; then
    DEF_ITEM="$( [ "$DEFAULT_LANG" = es ] && echo Español || echo English )"
    cat > "$TMP/lang.applescript" <<OSA
set r to choose from list {"English", "Español"} with title "DeskHUD" with prompt "Widget language · Idioma de los widgets" default items {"$DEF_ITEM"} OK button name "OK" cancel button name "Cancel"
if r is false then return "CANCEL"
return item 1 of r
OSA
    L_ITEM="$(osascript "$TMP/lang.applescript" 2>/dev/null || echo CANCEL)"
    [ "$L_ITEM" != "CANCEL" ] || { echo "Cancelled · Cancelado"; exit 1; }
    [ "$L_ITEM" = "Español" ] && LANG_CHOICE=es || LANG_CHOICE=en
  else
    a=""
    if [ -r /dev/tty ]; then read -r -p "  Language / Idioma [en/es] ($DEFAULT_LANG): " a </dev/tty || true; fi
    LANG_CHOICE="${a:-$DEFAULT_LANG}"
  fi
fi
case "$LANG_CHOICE" in en|es) ;; *) echo "Language must be en or es · El idioma debe ser en o es" >&2; exit 1 ;; esac

# t "English" "Español"
t() { if [ "$LANG_CHOICE" = es ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
bold() { printf '\033[1m%s\033[0m\n' "$*"; }
info() { printf '  %s\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
die()  { printf '\n  \033[31m✗ %s\033[0m\n\n' "$*" >&2; exit 1; }

# ASCII banner: project name, what it does and the author.
banner() {
  local C=$'\033[38;5;45m' M=$'\033[38;5;205m' D=$'\033[2m' R=$'\033[0m'
  printf '\n%s' "$C"
  cat <<'ART'
   ██████╗ ███████╗███████╗██╗  ██╗██╗  ██╗██╗   ██╗██████╗
   ██╔══██╗██╔════╝██╔════╝██║ ██╔╝██║  ██║██║   ██║██╔══██╗
   ██║  ██║█████╗  ███████╗█████╔╝ ███████║██║   ██║██║  ██║
   ██║  ██║██╔══╝  ╚════██║██╔═██╗ ██╔══██║██║   ██║██║  ██║
   ██████╔╝███████╗███████║██║  ██╗██║  ██║╚██████╔╝██████╔╝
   ╚═════╝ ╚══════╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝ ╚═════╝ ╚═════╝
ART
  printf '%s' "$R"
  printf '   %s%s%s\n'   "$M" "$(t 'Retro-futuristic widgets for your macOS desktop' 'Widgets retro-futuristas para tu escritorio macOS')" "$R"
  printf '   %s%s%s\n'   "$D" "$(t 'They sit above the wallpaper, below your windows. Pick the ones you want.' 'Van sobre el fondo y bajo tus ventanas. Elige los que quieras.')" "$R"
  printf '   %s%s%s\n\n' "$D" "$(t 'created by Amanda Dueñas Gandara' 'creado por Amanda Dueñas Gandara')" "$R"
}

label_for() {
  case "$1" in
    system)   t "System — CPU, memory, disk, network and battery" "Sistema — CPU, memoria, disco, red y batería" ;;
    projects) t "My apps — your projects, sorted by activity"     "Mis apps — tus proyectos, ordenados por actividad" ;;
    training) t "Training — your week, pace and km from Strava"   "Entrenos — semana, ritmo y kilómetros de Strava" ;;
    claude)   t "Claude — what's left of your plan (session and week)" "Claude — lo que te queda del plan (sesión y semana)" ;;
    calendar) t "Calendar — Apple Calendar, TimeTree, Strava and your own calendars" "Calendario — Apple Calendar, TimeTree, Strava y tus propios calendarios" ;;
    weather)   t "Weather — now, the next hours and the next 5 days" "Tiempo — ahora, las próximas horas y los próximos 5 días" ;;
    reminders) t "Reminders — your pending Apple Reminders, tick them off" "Recordatorios — tus recordatorios pendientes, márcalos como hechos" ;;
    focus)     t "Focus — Pomodoro timer and today's focus time" "Enfoque — temporizador Pomodoro y tu tiempo de concentración" ;;
    clock)     t "Clock — your time and the time in other cities" "Reloj — tu hora y la de otras ciudades" ;;
    countdown) t "Countdown — days left to the dates you add" "Cuenta atrás — días que faltan para tus fechas" ;;
    notes)     t "Notes — a quick note on your desktop" "Notas — una nota rápida en tu escritorio" ;;
    currency)  t "Currency — live exchange rates" "Divisas — tipos de cambio en vivo" ;;
    habits)    t "Habits — tick off your daily habits" "Hábitos — marca tus hábitos diarios" ;;
  esac
}
short_for() {
  case "$1" in
    system) t System Sistema ;; projects) t "My apps" "Mis apps" ;; training) t Training Entrenos ;; claude) echo Claude ;; calendar) t Calendar Calendario ;;
    weather) t Weather Tiempo ;; reminders) t Reminders Recordatorios ;; focus) t Focus Enfoque ;;
    clock) t Clock Reloj ;; countdown) t Countdown "Cuenta atrás" ;;
    notes) t Notes Notas ;; currency) t Currency Divisas ;; habits) t Habits Hábitos ;;
  esac
}
id_for() {  # from a dialog label back to the id
  for id in $ALL_IDS; do [ "$1" = "$(label_for "$id")" ] && { echo "$id"; return; }; done
}
ask_tty() {  # $1 question, $2 default (y/n) → 0 if yes
  local a=""
  if [ "$ASSUME_YES" -eq 1 ]; then [ "$2" = "y" ]; return; fi
  if [ -r /dev/tty ]; then read -r -p "  $1 [$( [ "$2" = y ] && echo Y/n || echo y/N )] " a </dev/tty || true; fi
  a="${a:-$2}"; case "$a" in y|Y|yes|s|S|si|sí) return 0 ;; *) return 1 ;; esac
}

banner

# ── Requirements ─────────────────────────────────────────────────────────────
[ "$(uname)" = "Darwin" ] || die "$(t "DeskHUD only runs on macOS." "DeskHUD solo funciona en macOS.")"
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "$MACOS_MAJOR" -ge 13 ] || die "$(t "You need macOS 13 Ventura or later" "Necesitas macOS 13 Ventura o posterior") ($(sw_vers -productVersion))."
if ! xcrun --find swift >/dev/null 2>&1; then
  warn "$(t "Apple's command line tools are missing (needed to build)." "Faltan las herramientas de desarrollo de Apple (necesarias para compilar).")"
  xcode-select --install 2>/dev/null || true
  die "$(t "Accept the install that just opened, then run this installer again." "Acepta la instalación que se acaba de abrir y vuelve a ejecutar este instalador.")"
fi
ok "macOS $(sw_vers -productVersion) · Swift"

# ── Source: this folder, or download it from GitHub ─────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo "")"
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/Package.swift" ] && [ -d "$SCRIPT_DIR/Sources/DeskHUD" ]; then
  SRC="$SCRIPT_DIR"
else
    SRC="$TMP/deskhud"; mkdir -p "$SRC"
  info "$(t "Downloading DeskHUD from" "Descargando DeskHUD de") github.com/$REPO…"
  curl -fsSL "https://codeload.github.com/$REPO/tar.gz/refs/heads/$BRANCH" | tar -xz -C "$SRC" --strip-components 1 \
    || die "$(t "Could not download the code from" "No se pudo descargar el código de") github.com/$REPO."
  ok "$(t "Code downloaded" "Código descargado")"
fi
ok "$(t "Language: English" "Idioma: español")"
[ "$MIGRATED" = 1 ] && ok "$(t "MacPulse replaced by DeskHUD (settings and data kept)" "MacPulse sustituido por DeskHUD (ajustes y datos conservados)")"

previous_widgets() {
  defaults read "$DOMAIN" DeskHUD.widgets 2>/dev/null | tr -d ' ",()' | grep -v '^$' | tr '\n' ' ' || true
}

# ── 1. Which widgets ─────────────────────────────────────────────────────────
if [ "$REINSTALL" -eq 1 ] && [ -z "$WIDGETS" ]; then
  WIDGETS="$(previous_widgets)"; [ -n "$WIDGETS" ] || WIDGETS="$ALL_IDS"
fi
if [ -z "$WIDGETS" ]; then
  PREV="$(previous_widgets)"; [ -n "$PREV" ] || PREV="$ALL_IDS"
  if have_gui; then
    ITEMS=""; DEFAULTS=""
    for id in $ALL_IDS; do
      ITEMS="$ITEMS\"$(label_for "$id")\", "
      case " $PREV " in *" $id "*) DEFAULTS="$DEFAULTS\"$(label_for "$id")\", " ;; esac
    done
    ITEMS="${ITEMS%, }"; DEFAULTS="${DEFAULTS%, }"
    cat > "$TMP/choose.applescript" <<OSA
set r to choose from list {$ITEMS} with title "DeskHUD" with prompt "$(t "Which widgets do you want on your desktop?" "¿Qué widgets quieres en tu escritorio?")
($(t "⌘-click to pick several" "⌘-clic para elegir varios"))" default items {$DEFAULTS} OK button name "$(t Install Instalar)" cancel button name "$(t Cancel Cancelar)" with multiple selections allowed
if r is false then return "CANCEL"
set AppleScript's text item delimiters to linefeed
return r as text
OSA
    CHOICE="$(osascript "$TMP/choose.applescript" 2>/dev/null || true)"
    [ "$CHOICE" != "CANCEL" ] && [ -n "$CHOICE" ] || die "$(t "Install cancelled." "Instalación cancelada.")"
    WIDGETS=""
    while IFS= read -r line; do [ -n "$line" ] && WIDGETS="$WIDGETS $(id_for "$line")"; done <<<"$CHOICE"
  else
    echo "  $(t "Which widgets do you want?" "¿Qué widgets quieres?")"
    WIDGETS=""
    for id in $ALL_IDS; do
      d=n; case " $PREV " in *" $id "*) d=y ;; esac
      if ask_tty "$(label_for "$id")" "$d"; then WIDGETS="$WIDGETS $id"; fi
    done
  fi
fi
WIDGETS="$(echo "$WIDGETS" | tr ',' ' ' | xargs)"
for id in $WIDGETS; do case " $ALL_IDS " in *" $id "*) ;; *) die "$(t "Unknown widget" "Widget desconocido"): $id" ;; esac; done
[ -n "$WIDGETS" ] || die "$(t "You didn't pick any widget." "No has elegido ningún widget.")"
has() { case " $WIDGETS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
ok "Widgets: $(for id in $WIDGETS; do printf '%s · ' "$(short_for "$id")"; done | sed 's/ · $//')"

# ── 2. Projects folder (any folder; it can be changed later from the widget) ─
if has projects && [ -z "$PROJECTS_DIR" ]; then
  PREV_DIR="$(defaults read "$DOMAIN" DeskHUD.projects.folder 2>/dev/null || true)"
  if { [ "$REINSTALL" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; } && [ -n "$PREV_DIR" ]; then
    PROJECTS_DIR="$PREV_DIR"
  elif have_gui; then
    START="${PREV_DIR:-$HOME/Documents}"; [ -d "$START" ] || START="$HOME"
    cat > "$TMP/folder.applescript" <<OSA
set f to choose folder with prompt "$(t "My apps: choose the folder where you keep your projects (each subfolder is a project). Tip: ⌘⇧G to type a path." "Mis apps: elige la carpeta donde guardas tus proyectos (cada subcarpeta es un proyecto). Truco: ⌘⇧G para escribir una ruta.")" default location (POSIX file "$START")
return POSIX path of f
OSA
    PROJECTS_DIR="$(osascript "$TMP/folder.applescript" 2>/dev/null || true)"
    [ -n "$PROJECTS_DIR" ] || die "$(t "Install cancelled." "Instalación cancelada.")"
  else
    d="${PREV_DIR:-$HOME/Documents}"
    if [ "$ASSUME_YES" -eq 0 ] && [ -r /dev/tty ]; then read -r -p "  $(t "Your projects folder" "Carpeta de tus proyectos") [$d]: " PROJECTS_DIR </dev/tty || true; fi
    PROJECTS_DIR="${PROJECTS_DIR:-$d}"
  fi
fi
if has projects; then
  PROJECTS_DIR="${PROJECTS_DIR/#\~/$HOME}"; PROJECTS_DIR="${PROJECTS_DIR%/}"
  [ -d "$PROJECTS_DIR" ] || die "$(t "Folder not found" "No existe la carpeta"): $PROJECTS_DIR"
  ok "$(t Projects Proyectos): $PROJECTS_DIR"
fi

# ── 3. Claude: hook into Claude Code's status line ──────────────────────────
# Claude Code only hands the plan limits to its status line. For the widget to read them,
# the status line goes through a tiny script that saves them and then shows your usual one.
SETTINGS="$CLAUDE_DIR/settings.json"
if has claude; then
  CLAUDE_STATE="$("$SRC/scripts/claude-statusline.sh" status 2>/dev/null || echo invalid-settings)"
  if [ "$CLAUDE_STATE" = "invalid-settings" ]; then
    warn "$(t "Could not read" "No se pudo leer") $SETTINGS ($(t "invalid JSON?" "¿JSON no válido?")). $(t "The Claude widget is installed, but not connected." "El widget Claude se instala, pero sin conectar.")"
    CLAUDE_HOOK=no
  elif [ "$CLAUDE_STATE" = "connected" ]; then
    ok "$(t "Claude Code is already connected to the widget" "Claude Code ya está conectado al widget")"
    CLAUDE_HOOK=done
  elif [ -z "$CLAUDE_HOOK" ] && { [ "$REINSTALL" -eq 1 ] || [ "$ASSUME_YES" -eq 1 ]; }; then
    CLAUDE_HOOK=skip   # never touch Claude Code's settings without asking (use --claude-statusline yes)
  elif [ -z "$CLAUDE_HOOK" ]; then
    MSG="$(t "The Claude widget needs your plan limits, which Claude Code only gives to its status line.

A small step is added to that status line ($SETTINGS): it saves only the percentages and reset times on your Mac, then shows your usual status line. Nothing else is read or sent. The uninstaller undoes it." "El widget Claude necesita los límites de tu plan, que Claude Code solo da a su barra de estado.

Se añade un pequeño paso a esa barra ($SETTINGS): guarda solo los porcentajes y las horas de renovación en tu Mac, y después muestra tu barra de siempre. No se lee ni se envía nada más. El desinstalador lo deshace.")"
    if have_gui; then
      NOW_NOT="$(t "Not now" "Ahora no")"; CONNECT="$(t Connect Conectar)"
      R="$(osascript -e "display dialog \"$(echo "$MSG" | sed 's/"/\\"/g')\" with title \"DeskHUD · Claude\" buttons {\"$NOW_NOT\", \"$CONNECT\"} default button \"$CONNECT\"" -e 'button returned of result' 2>/dev/null || echo "$NOW_NOT")"
      [ "$R" = "$CONNECT" ] && CLAUDE_HOOK=yes || CLAUDE_HOOK=no
    else
      echo; echo "$MSG" | sed 's/^/  /'; echo
      ask_tty "$(t "Connect Claude Code's status line?" "¿Conectar la barra de estado de Claude Code?")" y && CLAUDE_HOOK=yes || CLAUDE_HOOK=no
    fi
  fi
fi

# ── 4. Build ─────────────────────────────────────────────────────────────────
echo
info "$(t "Building (the first time takes a minute or two)…" "Compilando (la primera vez tarda uno o dos minutos)…")"
LOG="$TMP/build.log"
( cd "$SRC" && ./scripts/build.sh >"$LOG" 2>&1 ) || { tail -20 "$LOG"; cp "$LOG" "${TMPDIR:-/tmp}/deskhud-build.log"; die "$(t "Build failed (full log:" "Falló la compilación (registro completo:") ${TMPDIR:-/tmp}/deskhud-build.log)."; }
ok "$(t "App built" "App compilada")"

# ── 5. Install and start ─────────────────────────────────────────────────────
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x DeskHUD 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/LaunchAgents"
rm -rf "$APP_DEST"
cp -R "$SRC/build/DeskHUD.app" "$APP_DEST"
ok "$(t "Installed in" "Instalada en") ~/Applications/DeskHUD.app"

# Keep an uninstaller at hand even for curl installs (no source folder)
mkdir -p "$SUPPORT/scripts"
cp "$SRC/uninstall.sh" "$SUPPORT/uninstall.sh"
cp "$SRC/scripts/claude-statusline.sh" "$SUPPORT/scripts/claude-statusline.sh"
chmod +x "$SUPPORT/uninstall.sh" "$SUPPORT/scripts/claude-statusline.sh"

# Choices (saved positions and sizes are left alone)
# shellcheck disable=SC2086
defaults write "$DOMAIN" DeskHUD.widgets -array $WIDGETS
defaults write "$DOMAIN" DeskHUD.language -string "$LANG_CHOICE"
if has projects; then defaults write "$DOMAIN" DeskHUD.projects.folder -string "$PROJECTS_DIR"; fi

if [ "$CLAUDE_HOOK" = "yes" ]; then
  "$SRC/scripts/claude-statusline.sh" connect >/dev/null || die "$(t "Could not update" "No se pudo actualizar") $SETTINGS."
  ok "$(t "Claude Code connected: the widget fills in as soon as Claude Code replies" "Claude Code conectado: el widget se rellena en cuanto Claude Code responda")"
elif has claude && [ "$CLAUDE_HOOK" = "no" ]; then
  warn "$(t "Claude not connected: run the installer again whenever you want." "Claude sin conectar: vuelve a ejecutar el instalador cuando quieras.")"
fi

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$APP_DEST/Contents/MacOS/DeskHUD</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key>
  <dict><key>SuccessfulExit</key><false/></dict>
  <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
launchctl bootstrap "gui/$(id -u)" "$PLIST"
ok "$(t "Running: it will start by itself every time you log in" "En marcha: arrancará solo cada vez que inicies sesión")"

echo
bold "$(t "Done." "Listo.")"
has training && info "• $(t "Training: press «Connect to Strava» in the widget and follow the 3 steps." "Entrenos: pulsa «Conectar con Strava» en el widget y sigue los 3 pasos.")"
has weather && info "• $(t "Weather: click the pin to choose your city." "Tiempo: pulsa el alfiler para elegir tu ciudad.")"
has reminders && info "• $(t "Reminders: click «Allow access» the first time; click a circle to tick a reminder off." "Recordatorios: pulsa «Permitir acceso» la primera vez; pulsa un círculo para marcar un recordatorio como hecho.")"
has focus && info "• $(t "Focus: click the ring to start; right click to change the block length." "Enfoque: pulsa el anillo para empezar; clic derecho para cambiar la duración del bloque.")"
has calendar && info "• $(t "Calendar: click a source at the top to connect it or show/hide it; click + to add any calendar from its iCal link." "Calendario: pulsa una fuente arriba para conectarla o mostrarla/ocultarla; pulsa + para añadir cualquier calendario con su enlace iCal.")"
has projects && info "• $(t "My apps: if macOS asks for access to the folder, click Allow. Change the folder any time with the folder button or a right click." "Mis apps: si macOS pide acceso a la carpeta, pulsa Permitir. Cambia la carpeta cuando quieras con el botón de carpeta o con clic derecho.")"
info "• $(t "Drag a widget to move it; drag any corner to resize it." "Arrastra un widget para moverlo; arrastra cualquier esquina para cambiar su tamaño.")"
info "• $(t "Right click a widget: size, opacity, lock position, or remove just that widget." "Clic derecho en un widget: tamaño, opacidad, bloquear posición o quitar solo ese widget.")"
info "• $(t "To change widgets or language, run the installer again." "Para cambiar de widgets o de idioma, vuelve a ejecutar el instalador.")"
info "• $(t "To remove everything:" "Para quitarlo todo:") \"$SUPPORT/uninstall.sh\""
echo
