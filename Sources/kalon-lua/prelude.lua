-- What every extension gets: the "kalon" table.
local json = {}
local esc = { ['"'] = '\\"', ['\\'] = '\\\\', ['\n'] = '\\n', ['\r'] = '\\r', ['\t'] = '\\t' }
function json.encode(v, depth)
  local t = type(v)
  if t == "table" then
    local out = {}
    depth = (depth or 0) + 1; if depth > 60 then error("a table inside itself cannot be shown") end
    if #v > 0 or next(v) == nil then
      for _, x in ipairs(v) do out[#out + 1] = json.encode(x, depth) end
      return "[" .. table.concat(out, ",") .. "]"
    end
    for k, x in pairs(v) do out[#out + 1] = json.encode(tostring(k)) .. ":" .. json.encode(x, depth) end
    return "{" .. table.concat(out, ",") .. "}"
  elseif t == "string" then
    return '"' .. v:gsub('[%c"\\]', function(c) return esc[c] or string.format("\\u%04x", c:byte()) end) .. '"'
  elseif t == "number" then return (v ~= v or v == math.huge or v == -math.huge) and "null" or string.format("%.14g", v)
  elseif t == "boolean" then return tostring(v) end
  return "null"
end
function json.decode(s)
  local i = 1
  local value
  local function skip() i = s:find("%S", i) or #s + 1 end
  local function str()
    local out = {}; i = i + 1
    while true do
      local c = s:sub(i, i)
      if c == "" then error("unfinished text in JSON") elseif c == '"' then i = i + 1; return table.concat(out)
      elseif c == "\\" then
        local e = s:sub(i + 1, i + 1); i = i + 2
        if e == "u" then
          local n = tonumber(s:sub(i, i + 3), 16) or error("a broken \\u in JSON"); i = i + 4
          if n >= 0xD800 and n < 0xDC00 and s:sub(i, i + 1) == "\\u" then
            n = 0x10000 + (n - 0xD800) * 1024 + (tonumber(s:sub(i + 2, i + 5), 16) or 0xDC00) - 0xDC00; i = i + 6
          end
          out[#out + 1] = utf8.char(n)
        else out[#out + 1] = ({ n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" })[e] or e end
      else local j = s:find('["\\]', i) or #s + 1; out[#out + 1] = s:sub(i, j - 1); i = j end
    end
  end
  function value()
    skip(); local c = s:sub(i, i)
    if c == '"' then return str() end
    if c == "{" or c == "[" then
      local out, close = {}, c == "{" and "}" or "]"; i = i + 1; skip()
      if s:sub(i, i) == close then i = i + 1; return out end
      while true do
        if close == "}" then skip(); local k = str(); skip(); i = i + 1; out[k] = value() else out[#out + 1] = value() end
        skip(); local d = s:sub(i, i); i = i + 1
        if d == close then return out elseif d ~= "," then error("unexpected '" .. d .. "' in JSON") end
      end
    end
    local w = s:match("^[%w%.%+%-]+", i) or error("unexpected '" .. c .. "' in JSON"); i = i + #w
    if w == "true" then return true elseif w == "false" then return false elseif w == "null" then return nil end
    return tonumber(w) or error("unexpected '" .. w .. "' in JSON")
  end
  local out = value(); skip()
  if i <= #s then error("unexpected text after the JSON") end
  return out
end

--- The same for an answer from the internet, which may be nothing or a web page: a table, or nil.
function json.read(s) local ok, t = pcall(json.decode, s or ""); return ok and type(t) == "table" and t or nil end

local timers, handlers = {}, {}
kalon = { version = 1, json = json, settings = json.decode(os.getenv("KALON_SETTINGS") or "{}") }

--- Shows this in the bar: { text=, icon=, color=, panel={ {type="text"|"note"|"button"|"check"|"switch"|"choice"|"picture"|"input"|"progress"|"slider", ...} } }
--- seconds= is how long the text will be there: one too long for the bar glides to its end in that time. wave=true shows dancing bars
--- in place of the text on a bar at the side of the screen, and wave=false bars that stand still.
--- click="..." is what a click on the widget does for now, instead of opening the panel: a name as for a button.
--- The person can also put it among the buttons of the control center, where the panel is a page. Its name there is the one in
--- extension.toml, with this icon= and text=. place="control" in extension.toml suggests that place to those who switch it on.
--- active=true lights its button there. With only that button it runs while the control center is open, and is ended about 45 seconds
--- after. running=true says that it is in the middle of something, such as counting down: it goes on until it says so no more, and
--- shows in the bar for as long. For screen recordings Kalon does that by itself.
--- A "choice" is one of a few: { items={ {text=, icon=, choice=}, ... }, value=CHOICE, action= }. Without a text= of its own it fills the
--- width, as tabs do. A press sends the choice with the action, five items at most. With other={min=1, max=180} a small field stands
--- after them for any other whole number, which is sent with the action in the same way.
--- A "picture" is a PNG from the extension's own data folder: { name="last.png", text= what VoiceOver says, action= }. Without an action
--- it is no button. Show the panel again when the file has changed. With drag="picture" it can be dragged into other apps. An extension
--- with the "recording" permission can say drag="shot" or drag="film" instead: then the last screenshot or film itself is dragged.
--- An action "setting.KEY" changes one of the extension's own settings: a choice to one of its options, a number within its limits.
--- A "progress" with text="" and detail="" is the bar alone.
--- A "text" or "note" with align="center" stands in the middle. A "text" can have size="big" or size="small". A "progress" can have a detail= in place of its percent, and a color=.
function kalon.show(t) io.stdout:write(json.encode(t), "\n"); io.stdout:flush() end
--- A notification from the extension, under its name. It goes where all of them go, so it waits while "Do not disturb" is on.
--- One a second at most.
function kalon.notify(title, text) kalon.show { notify = { title = tostring(title), text = tostring(text or "") } } end
--- Runs f now, then every so many seconds.
function kalon.every(seconds, f) local t = { at = 0, every = math.max(0.1, tonumber(seconds) or 1), f = f }; timers[#timers + 1] = t; return t end
--- Runs f once, later.
function kalon.after(seconds, f) local t = { at = __now() + seconds, f = f }; timers[#timers + 1] = t; return t end
function kalon.cancel(t) t.off = true end
--- Runs f when a panel button, a slider, a text field or a click sends this name. With the "music" or "system" permission,
--- those names come by themselves: f gets the song, or how busy the Mac is.
--- With the "recording" permission, "recording" tells { phase="idle"|"starting"|"recording"|"saving", kind="film"|"shot", seconds=, count=, problem=,
--- file=, picture=, shot={ file=, copied=, picture= } }: file and picture are the last film's, shot is the last screenshot. A picture is a
--- name for a "picture" row. Buttons may use record.screen, record.region, record.window, record.stop, record.open, record.show, record.copy
--- and record.shrink, and shot.screen, shot.region, shot.window, shot.open, shot.show and shot.copy.
function kalon.on(name, f) handlers[name] = f end
--- Runs a command and returns what it printed. Needs the "commands" permission.
function kalon.run(command) local p = assert(io.popen(command)); local out = p:read("a"); p:close(); return out end
--- Fetches a web address. Needs the "network" permission. Returns the text, or nil when offline.
function kalon.http(url)
  local out = kalon.run("/usr/bin/curl -sSfL --proto =http,https --max-time 15 '" .. url:gsub("'", "%%27") .. "'")
  return out ~= "" and out or nil
end
function kalon.escape(s) return (s:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)) end
--- The time somewhere else: kalon.time("Asia/Tokyo", "%H:%M"). Also gives the seconds between there and Greenwich.
kalon.time = __time
--- Seconds that only go up, for measuring how long something took.
kalon.now = __now
--- Remembers a small table between runs.
function kalon.save(t)                                      -- written beside it first, so a crash never leaves half a file
  local path = os.getenv("KALON_DATA") .. "/data.json"
  local f = assert(io.open(path .. ".new", "w")); f:write(json.encode(t)); f:close(); assert(os.rename(path .. ".new", path))
end
function kalon.load() local f = io.open(os.getenv("KALON_DATA") .. "/data.json"); if not f then return {} end; local s = f:read("a"); f:close(); local ok, t = pcall(json.decode, s); return ok and t or {} end
print = function(...) local t = table.pack(...); for i = 1, t.n do t[i] = tostring(t[i]) end; io.stderr:write(table.concat(t, "\t"), "\n") end

-- A mistake in one callback is written to the log and the rest goes on. Several in a row without one success end the extension.
local mistakes = 0
local function try(f, ...)
  local ok, why = xpcall(f, debug.traceback, ...)
  if ok then mistakes = 0; return end
  io.stderr:write(why, "\n"); mistakes = mistakes + 1
  if mistakes >= 5 then error((why:match("^[^\n]*")), 0) end
end

function __run()
  while true do
    local now, ready = __now(), {}
    for _, t in ipairs(timers) do if not t.off and t.at <= now then ready[#ready + 1] = t end end
    for _, t in ipairs(ready) do
      if not t.off then
        if t.every then t.at = now + t.every else t.off = true end
        try(t.f)
      end
    end
    local due = math.huge                                  -- timers made just now count too
    for i = #timers, 1, -1 do if timers[i].off then table.remove(timers, i) else due = math.min(due, timers[i].at) end end
    local line = __wait(due == math.huge and -1 or math.max(0, due - __now()))
    if line == false then return end
    if line then
      local ok, m = pcall(json.decode, line)
      local f = ok and type(m) == "table" and handlers[m.name]
      if f then
        if m.name == "music" and m.value.playing then m.value.position = m.value.position + __now() - m.at end  -- it played on while this waited
        try(f, m.value)
      end
    end
  end
end
