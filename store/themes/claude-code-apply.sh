#!/bin/sh
# Claude Code holds one theme at a time: point "theme" in its settings at the one for the mode in use.
# Only from one of ours: a theme chosen there by hand stays.
case "$KALON_MODE" in light|dark) ;; *) exit 0 ;; esac
[ -f "$HOME/.claude/settings.json" ] || exit 0
exec /usr/bin/python3 -I - "$KALON_FILE" "$KALON_MODE" <<'PY'
import json, os, sys, tempfile
name, mode = sys.argv[1], sys.argv[2]
path = os.path.realpath(os.path.expanduser("~/.claude/settings.json"))
with open(path, encoding="utf-8") as f:
    settings = json.load(f)
now, new = str(settings.get("theme", "")), "custom:" + name + "-" + mode
ours = ["custom:" + base + side for base in (name, "wallpaper") for side in ("", "-light", "-dark")]
if now != new and now in ours:
    settings["theme"] = new
    handle, temp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".settings-")
    with os.fdopen(handle, "w", encoding="utf-8") as f:
        json.dump(settings, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.chmod(temp, os.stat(path).st_mode & 0o7777)
    os.replace(temp, path)
PY
