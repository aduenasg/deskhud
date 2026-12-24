#!/bin/bash
# DeskHUD · hook into Claude Code's status line
#
# Claude Code only gives the plan limits (rate_limits) to its status line. This script makes
# the status line go through a small step that saves those limits for the Claude widget,
# then shows the status line you already had. Fully reversible.
#
#   claude-statusline.sh status       → connected | not-connected | invalid-settings
#   claude-statusline.sh connect
#   claude-statusline.sh disconnect   → puts settings.json back as it was
#
# Uses CLAUDE_CONFIG_DIR if set (default ~/.claude).
set -euo pipefail
DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$DIR/settings.json"
WRAPPER="$DIR/deskhud-statusline.sh"
ORIG_CMD="$DIR/deskhud-statusline.original-command"
ORIG_JSON="$DIR/deskhud-statusline.original.json"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/lib.js" <<'JS'
ObjC.import('Foundation');
function readText(p) {
  const s = $.NSString.stringWithContentsOfFileEncodingError(p, $.NSUTF8StringEncoding, null);
  return (s && !s.isNil()) ? ObjC.unwrap(s) : null;
}
function writeText(p, t) {
  if (!$(t).writeToFileAtomicallyEncodingError(p, true, $.NSUTF8StringEncoding, null)) throw new Error('could not write ' + p);
}
function run(argv) {
  const [cmd, settings, wrapper, origCmd, origJson] = argv;
  const text = readText(settings);
  let j = {};
  if (text !== null && text.trim() !== '') { try { j = JSON.parse(text); } catch (e) { return 'invalid-settings'; } }
  const sl = j.statusLine;
  const ours = !!(sl && typeof sl.command === 'string' && sl.command.indexOf('deskhud-statusline.sh') >= 0);
  if (cmd === 'status') return ours ? 'connected' : 'not-connected';
  if (cmd === 'connect') {
    if (ours) return 'connected';
    writeText(origJson, JSON.stringify(sl === undefined ? null : sl, null, 2));
    writeText(origCmd, (sl && sl.type === 'command' && typeof sl.command === 'string') ? sl.command : '');
    const next = Object.assign({}, (sl && typeof sl === 'object') ? sl : {}, { type: 'command', command: 'bash "' + wrapper + '"' });
    if (next.refreshInterval === undefined) next.refreshInterval = 10;
    j.statusLine = next;
    writeText(settings, JSON.stringify(j, null, 2) + '\n');
    return 'connected';
  }
  if (cmd === 'disconnect') {
    if (!ours) return 'not-connected';
    const prevText = readText(origJson);
    const prev = prevText ? JSON.parse(prevText) : null;
    if (prev === null) delete j.statusLine; else j.statusLine = prev;
    writeText(settings, JSON.stringify(j, null, 2) + '\n');
    return 'not-connected';
  }
  return 'unknown-command';
}
JS

js() { osascript -l JavaScript "$TMP/lib.js" "$1" "$SETTINGS" "$WRAPPER" "$ORIG_CMD" "$ORIG_JSON"; }

case "${1:-}" in
  status) js status ;;
  connect)
    mkdir -p "$DIR"
    [ "$(js status)" = "invalid-settings" ] && { echo invalid-settings; exit 1; }
    cat > "$WRAPPER" <<'SH'
#!/bin/bash
# DeskHUD: saves the Claude plan limits (only percentages and reset times) for the Claude widget,
# then shows the status line you already had. Added and removed by DeskHUD's installer.
input=$(cat)
app="$HOME/Applications/DeskHUD.app"
# Only DeskHUD builds that understand --save-claude-limits (build 2 or later)
v="$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist" 2>/dev/null || echo 0)"
if [ "${v%%.*}" -ge 2 ] 2>/dev/null; then
  printf '%s' "$input" | "$app/Contents/MacOS/DeskHUD" --save-claude-limits >/dev/null 2>&1
fi
orig="$(dirname "$0")/deskhud-statusline.original-command"
if [ -s "$orig" ]; then printf '%s' "$input" | bash -c "$(cat "$orig")"; fi
exit 0
SH
    chmod +x "$WRAPPER"
    js connect ;;
  disconnect)
    r="$(js disconnect)"
    rm -f "$WRAPPER" "$ORIG_CMD" "$ORIG_JSON"
    echo "$r" ;;
  *) sed -n '2,12p' "$0"; exit 2 ;;
esac
