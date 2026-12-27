local state, since, tick = { phase = "idle" }, 0, nil

local function button(text, action) return { type = "button", text = text, action = action } end
local function clock(seconds)
  local s = math.floor(seconds)
  if s < 3600 then return string.format("%d:%02d", s // 60, s % 60) end
  return string.format("%d:%02d:%02d", s // 3600, s // 60 % 60, s % 60)
end

local sound = kalon.settings.sound or "Mac"
local mac, voice = sound == "Mac" or sound == "both", sound == "microphone" or sound == "both"
local heard = { none = "None", Mac = "System sound", microphone = "Microphone", both = "System sound and microphone" }
local pictures = { screen = "Full screen", window = "Window", region = "Region" }

local function item(text, icon, action, color) return { text = text, icon = icon, action = action, color = color } end
local function setting(mac, voice) return mac and voice and "both" or mac and "Mac" or voice and "microphone" or "none" end
local function switch(text, icon, on, choice, note)
  return { type = "switch", text = text, icon = icon, value = on and 1 or 0, choice = choice, note = note, action = "setting.sound" }
end

local function show()
  if state.phase == "recording" then
    local time = clock(kalon.now() - since)
    kalon.show { icon = "record.circle.fill", color = "error", text = time,
      panel = { { type = "text", text = "Recording", detail = time, strong = true },
        { type = "text", text = "Picture", detail = pictures[state.what] or "" }, { type = "text", text = "Sound", detail = heard[sound] },
        { type = "buttons", items = { item("Stop", "stop.fill", "record.stop", "error") } } } }
  elseif state.phase == "starting" then
    kalon.show { icon = "record.circle", color = "error", text = state.count and tostring(state.count) or "", click = "record.stop",
      panel = { button("Cancel", "record.stop") } }
  elseif state.phase == "saving" then
    kalon.show { icon = "record.circle", text = "…", panel = { { type = "note", text = "Saving" } } }
  else
    local rows = { { type = "buttons", items = { item("Full Screen", "display", "record.screen"), item("Window", "macwindow", "record.window"),
      item("Region", "rectangle.dashed", "record.region") } } }
    if state.problem then rows[#rows + 1] = { type = "note", text = state.problem } end
    if state.fix then rows[#rows + 1] = button("Open System Settings", state.fix) end
    rows[#rows + 1] = switch("Microphone", "mic", voice, setting(mac, not voice), state.microphone)
    rows[#rows + 1] = switch("System Sound", "speaker.wave.2", mac, setting(not mac, voice))
    if state.file then
      rows[#rows + 1] = { type = "text", text = "Last recording", strong = true, icon = "film" }
      rows[#rows + 1] = { type = "note", text = state.file }
      rows[#rows + 1] = { type = "buttons", small = true, items = { item("Open", "play.fill", "record.open"), item("Show in Folder", "folder", "record.show"),
        item("Copy", "doc.on.doc", "record.copy"), item("Make Smaller", "arrow.down.right.and.arrow.up.left", "record.shrink") } }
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
