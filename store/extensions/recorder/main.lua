local state, since, tick = { phase = "idle" }, 0, nil

local function button(text, action) return { type = "button", text = text, action = action } end
local function clock(seconds)
  local s = math.floor(seconds)
  if s < 3600 then return string.format("%d:%02d", s // 60, s % 60) end
  return string.format("%d:%02d:%02d", s // 3600, s // 60 % 60, s % 60)
end

local sound = kalon.settings.sound or "Mac"
local heard = { none = "None", Mac = "Mac", microphone = "Microphone", both = "Mac and microphone" }

local function show()
  if state.phase == "recording" then
    local time = clock(kalon.now() - since)
    kalon.show { icon = "record.circle.fill", color = "error", text = time,
      panel = { { type = "text", text = "Recording", detail = time }, { type = "text", text = "Sound", detail = heard[sound] },
        button("Stop", "record.stop") } }
  elseif state.phase == "starting" then
    kalon.show { icon = "record.circle", color = "error", text = state.count and tostring(state.count) or "", click = "record.stop",
      panel = { button("Cancel", "record.stop") } }
  elseif state.phase == "saving" then
    kalon.show { icon = "record.circle", text = "…", panel = { { type = "note", text = "Saving" } } }
  else
    local rows = { { type = "choice", text = "Sound", options = { "none", "Mac", "microphone", "both" }, value = sound, action = "setting.sound" },
      button("Full screen", "record.screen"), button("Region", "record.region"), button("Window", "record.window") }
    if state.problem then rows[#rows + 1] = { type = "note", text = state.problem } end
    if state.file then
      rows[#rows + 1] = { type = "text", text = "Last recording", strong = true, icon = "film" }
      rows[#rows + 1] = { type = "note", text = state.file }
      rows[#rows + 1] = button("Open", "record.open")
      rows[#rows + 1] = button("Show in folder", "record.show")
      rows[#rows + 1] = button("Copy", "record.copy")
      rows[#rows + 1] = button("Make smaller", "record.shrink")
    end
    kalon.show { icon = "record.circle", text = "", panel = rows }
  end
end

kalon.on("recording", function(now)
  state = now
  if tick then kalon.cancel(tick); tick = nil end
  if state.phase == "recording" then
    since = kalon.now() - (state.seconds or 0)
    tick = kalon.every(1, show)        -- it runs once straight away
  else
    show()
  end
end)
show()
