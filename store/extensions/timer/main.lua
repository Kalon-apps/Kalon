-- Focus, a break, focus again, and a long break after some rounds. The time left is what the clock says, never a count of ticks.
local function number(key, usual, least, most)
  return math.floor(math.min(most, math.max(least, tonumber(kalon.settings[key]) or usual)))
end
local focus, rest = number("minutes", 25, 1, 180), number("break_minutes", 5, 1, 60)
local long, after = number("long_minutes", 15, 1, 60), number("long_after", 4, 0, 12)
local seconds = kalon.settings.seconds ~= false

local names = { focus = "Focus", ["break"] = "Break", long = "Long break" }
local minutes = { focus = focus, ["break"] = rest, long = long }
local icons = { focus = "timer", ["break"] = "cup.and.saucer.fill", long = "cup.and.saucer.fill" }
local colors = { focus = "primary", ["break"] = "green", long = "green" }

-- state: "ready" (nothing going on), "running", "paused", or "waiting" for a press to start the next part.
local state, part, round = "ready", "focus", 1
local length, left, finish, timer = 0, 0, 0, nil      -- in seconds. finish is by kalon.now(), which goes on while the Mac sleeps

local function remaining() return state == "running" and finish - kalon.now() or left end

-- Kept for the next start of the bar. There the time of day counts, the only clock that is still the same then.
local ends
local function save()
  ends = state == "running" and math.floor(os.time() + remaining() + 0.5) or nil
  kalon.save(state == "ready" and {} or { state = state, part = part, round = round, length = length, left = state == "paused" and left or nil, ends = ends })
end

local function clock(s)
  if not seconds then return math.ceil(s / 60 - 1e-6) .. " min" end
  s = math.ceil(s - 1e-6)
  return string.format("%d:%02d", s // 60, s % 60)
end

local function button(text, icon, action, color) return { text = text, icon = icon, action = "send." .. action, color = color } end

local function choice(text, value, presets, key, most)
  local items = {}
  for i, n in ipairs(presets) do items[i] = { text = tostring(n), choice = tostring(n) } end
  return { type = "choice", text = text, value = tostring(value), items = items, action = "setting." .. key, other = { min = 1, max = most } }
end

local function show()
  if state == "ready" then
    kalon.show { icon = "timer", text = "", panel = {
      { type = "note", text = "Minutes" },
      choice("Focus", focus, { 25, 40, 60 }, "minutes", 180),
      choice("Break", rest, { 5, 10, 15 }, "break_minutes", 60),
      { type = "buttons", items = { button("Start", "play.fill", "toggle", "primary") } },
    } }
    return
  end
  local running, waits = state == "running", state == "waiting"
  local whole = waits and minutes[part] * 60 or length
  local now = waits and whole or math.max(0, remaining())
  local time = clock(now)
  local count = after > 0 and string.format("Round %d of %d", math.min(round, after), after) or "Round " .. round
  local panel = {
    { type = "text", text = names[part] .. (state == "paused" and ", paused" or ""), detail = count, strong = true },
    { type = "text", text = time, size = "big", strong = true, align = "center" },
  }
  if waits then
    panel[3] = { type = "note", text = "Press Start when you are ready.", align = "center" }
  else
    panel[3] = { type = "progress", text = "", detail = "", value = 1 - now / whole, color = colors[part] }
  end
  panel[4] = { type = "buttons", items = {
    button(running and "Pause" or waits and "Start" or "Resume", running and "pause.fill" or "play.fill", "toggle"),
    button("Skip", "forward.end.fill", "skip"),
    button("Stop", "stop.fill", "stop"),
  } }
  kalon.show {
    icon = state == "paused" and "pause.circle" or icons[part], color = colors[part],
    text = waits and "" or seconds and time or math.ceil(now / 60 - 1e-6) .. "m",
    active = running, running = true,                      -- with only a button in the control center, it is in the bar until Stop
    panel = panel,
  }
end

local function stop_waking() if timer then kalon.cancel(timer); timer = nil end end

local over
-- Wakes next when the time shown changes: at the next full second, or the next full minute without seconds.
local function wake()
  local unit, now = seconds and 1 or 60, remaining()
  timer = kalon.after(math.max(0.01, now - (math.ceil(now / unit - 1e-6) - 1) * unit), function()
    if remaining() <= 1e-6 then over(-remaining()); return end
    if math.abs(os.time() + remaining() - ends) > 2 then save() end        -- the clock was changed
    show()
    wake()
  end)
end

local function run(for_seconds)
  stop_waking()
  state, finish = "running", kalon.now() + for_seconds
  save(); show(); wake()
end

local function begin()
  length = minutes[part] * 60
  run(length)
end

-- What comes after this part.
local function advance()
  if part == "focus" then part = after > 0 and round >= after and "long" or "break"
  else round = part == "long" and 1 or round + 1; part = "focus" end
end

-- A part has ended, `late` seconds ago. It is said once. Found long after, as after a night asleep, the next one waits for a press:
-- parts that nobody saw do not run one after the other.
function over(late)
  stop_waking()
  local done = names[part]
  advance()
  kalon.notify(done .. " is over.", string.format("%s: %d minute%s.", names[part], minutes[part], minutes[part] == 1 and "" or "s"))
  local by_itself
  if part == "focus" then by_itself = kalon.settings.auto_focus == true else by_itself = kalon.settings.auto_break ~= false end
  if by_itself and late <= 60 then begin() else state = "waiting"; save(); show() end
end

kalon.on("toggle", function()
  if state == "running" then
    left = math.max(0, remaining()); stop_waking(); state = "paused"; save(); show()
  elseif state == "paused" then
    run(left)
  else
    if state == "ready" then part, round = "focus", 1 end
    begin()
  end
end)
kalon.on("skip", function() if state ~= "ready" then advance(); begin() end end)
kalon.on("stop", function() stop_waking(); state = "ready"; save(); show() end)

-- What was going on when the bar ended goes on.
local was = kalon.load()
if names[was.part] and type(was.round) == "number" and (was.state == "waiting" or type(was.length) == "number" and was.length > 0) then
  part, round, length = was.part, math.max(1, math.floor(was.round)), was.length
  if was.state == "waiting" then
    state = "waiting"
  elseif was.state == "paused" and type(was.left) == "number" and was.left > 0 then
    state, left = "paused", math.min(was.left, length)
  elseif was.state == "running" and type(was.ends) == "number" then
    local now = was.ends - os.time()
    state, finish = "running", kalon.now() + math.min(now, length)      -- a clock set back gives no more than the whole part
    if now <= 0 then over(-now) else ends = was.ends; wake() end
  end
end
show()
