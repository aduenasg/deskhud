#!/bin/bash
# DeskHUD · uninstaller: removes the app, its login item and its settings, and puts
# Claude Code's status line back the way it was before DeskHUD.
#   uninstall.sh          asks before deleting your Strava connection
#   uninstall.sh --all    deletes everything without asking
set -uo pipefail
LABEL="com.deskhud.widget"
SUPPORT="$HOME/Library/Application Support/DeskHUD"
LANG_CHOICE="$(defaults read com.deskhud.widget DeskHUD.language 2>/dev/null || echo en)"
t() { if [ "$LANG_CHOICE" = es ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
pkill -x DeskHUD 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Applications/DeskHUD.app"
defaults delete com.deskhud.widget 2>/dev/null || true
echo "  ✓ $(t "App, login item and settings removed" "App, arranque automático y ajustes eliminados")"

# Claude Code: restore the previous status line (only if DeskHUD changed it)
HERE="$(cd "$(dirname "$0")" && pwd)"
HOOK="$HERE/scripts/claude-statusline.sh"
[ -x "$HOOK" ] || HOOK="$SUPPORT/scripts/claude-statusline.sh"
if [ -x "$HOOK" ] && [ "$("$HOOK" status 2>/dev/null)" = "connected" ]; then
  # Temporary copy: the DeskHUD folder may be deleted below
  cp "$HOOK" "${TMPDIR:-/tmp}/deskhud-hook.sh" && "${TMPDIR:-/tmp}/deskhud-hook.sh" disconnect >/dev/null \
    && echo "  ✓ $(t "Claude Code status line restored" "Barra de estado de Claude Code restaurada")"
  rm -f "${TMPDIR:-/tmp}/deskhud-hook.sh"
fi

# Saved data (Strava connection and the latest Claude limits)
if [ -d "$SUPPORT" ]; then
  a=""
  if [ "${1:-}" = "--all" ]; then a=y
  elif [ -r /dev/tty ]; then read -r -p "  $(t "Also delete your Strava and TimeTree connections and saved data? [y/N]" "¿Borrar también las conexiones con Strava y TimeTree y los datos guardados? [s/N]") " a </dev/tty || true; fi
  case "$a" in y|Y|yes|s|S|si|sí) rm -rf "$SUPPORT"
      while security delete-generic-password -s DeskHUD.timetree >/dev/null 2>&1; do :; done   # TimeTree password
      echo "  ✓ $(t "Saved data deleted" "Datos guardados eliminados")" ;;
    *) rm -f "$SUPPORT/uninstall.sh"; rm -rf "$SUPPORT/scripts"; echo "  · $(t "Saved data kept in" "Datos guardados conservados en") $SUPPORT" ;; esac
fi
echo "  $(t "DeskHUD uninstalled." "DeskHUD desinstalado.")"
