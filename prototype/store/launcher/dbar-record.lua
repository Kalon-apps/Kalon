--[[@LAUNCHER@
name = "Record Screen"
description = "Start a video recording of the whole screen, or stop the one that runs. Screen recording, record video, stop recording."
symbol = "record.circle"
output = "notify"
timeout = 30
]]
-- The same command starts and stops. The video is on the Desktop, as with the recorder of macOS.
local said, why = @LAUNCHER@.exec({"/bin/sh", "-c", [[
note="${TMPDIR:-/tmp}/kalon-record"
if [ -f "$note" ]; then
  { read -r pid; read -r file; } < "$note"
  rm -f "$note"
  if ps -p "$pid" -o comm= | grep -q screencapture; then
    kill -INT "$pid"
    for _ in $(seq 100); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
    [ -s "$file" ] || { echo "Nothing was recorded. The launcher needs Screen Recording in System Settings."; exit; }
    open -R "$file"
    echo "Saved on the Desktop: ${file##*/}"
    exit
  fi
fi
sleep 0.4 # the launcher fades out first
file="$HOME/Desktop/Recording $(date '+%Y-%m-%d at %H.%M.%S').mov"
# It stops at the first key it reads, so it gets a pipe on which nothing ever comes.
rm -f "$note.keys"; mkfifo "$note.keys"
nohup /usr/sbin/screencapture -v -x "$file" <> "$note.keys" > /dev/null 2>&1 &
printf '%s\n%s\n' "$!" "$file" > "$note"
rm -f "$note.keys"
]]})
return said or why
