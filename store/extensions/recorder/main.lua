-- The tab in front, "shot" or "film". It is kept, because a changed setting starts this again.
local tab = kalon.load().tab == "film" and "film" or "shot"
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

-- What went wrong, in the tab it is about, and the place where it can be put right.
local function problem(rows)
  if state.kind and state.kind ~= tab then return end
  if state.problem then rows[#rows + 1] = { type = "note", text = state.problem } end
  if state.fix then rows[#rows + 1] = button("Open System Settings", state.fix) end
end

local function screenshot(rows)
  local after = kalon.settings.after
  local copy, save = after ~= "save", after ~= "copy"      -- one of them is always on
  local function goes(text, icon, on, choice, note)
    return { type = "switch", text = text, icon = icon, value = on and 1 or 0, choice = choice, note = note, action = "setting.after" }
  end
  rows[#rows + 1] = { type = "buttons", items = { item("Full Screen", "display", "shot.screen"), item("Window", "macwindow", "shot.window"),
    item("Region", "rectangle.dashed", "shot.region") } }
  problem(rows)
  rows[#rows + 1] = goes("Copy to Clipboard", "doc.on.clipboard", copy, copy and "save" or "copy and save")
  rows[#rows + 1] = goes("Save to Folder", "folder", save, save and "copy" or "copy and save", kalon.settings.shots or "~/Desktop")
  rows[#rows + 1] = { type = "choice", text = "Delay", icon = "timer", value = kalon.settings.delay or "none", action = "setting.delay", items = {
    { text = "None", choice = "none" }, { text = "5 s", choice = "5 seconds" }, { text = "10 s", choice = "10 seconds" } } }
  local last = state.shot
  if last then
    rows[#rows + 1] = { type = "text", text = "Last screenshot", strong = true, icon = "photo" }
    if last.picture then rows[#rows + 1] = { type = "picture", name = last.picture, text = "Last screenshot", drag = "shot",
      action = last.file and "shot.open" } end
    if last.file then
      rows[#rows + 1] = { type = "buttons", small = true, items = { item("Open", "arrow.up.forward.square", "shot.open"),
        item("Show in Folder", "folder", "shot.show"), item("Copy", "doc.on.doc", "shot.copy") } }
    else
      rows[#rows + 1] = { type = "note", text = "Copied to Clipboard", align = "center" }
    end
  end
end

local function record(rows)
  rows[#rows + 1] = { type = "buttons", items = { item("Full Screen", "display", "record.screen"), item("Window", "macwindow", "record.window"),
    item("Region", "rectangle.dashed", "record.region") } }
  problem(rows)
  rows[#rows + 1] = switch("Microphone", "mic", voice, setting(mac, not voice), state.microphone)
  rows[#rows + 1] = switch("System Sound", "speaker.wave.2", mac, setting(not mac, voice))
  if state.file then
    rows[#rows + 1] = { type = "text", text = "Last recording", strong = true, icon = "film" }
    if state.picture then rows[#rows + 1] = { type = "picture", name = state.picture, text = "Last recording", drag = "film",
      action = "record.open" } end
    rows[#rows + 1] = { type = "note", text = state.file }
    rows[#rows + 1] = { type = "buttons", small = true, items = { item("Open", "play.fill", "record.open"), item("Show in Folder", "folder", "record.show"),
      item("Copy", "doc.on.doc", "record.copy"), item("Make Smaller", "arrow.down.right.and.arrow.up.left", "record.shrink") } }
  end
end

local function show()
  if state.phase == "recording" then
    local time = clock(kalon.now() - since)
    kalon.show { icon = "record.circle.fill", color = "error", text = time, active = true,
      panel = { { type = "text", text = "Recording", detail = time, strong = true },
        { type = "text", text = "Picture", detail = pictures[state.what] or "" }, { type = "text", text = "Sound", detail = heard[sound] },
        { type = "buttons", items = { item("Stop", "stop.fill", "record.stop", "error") } } } }
  elseif state.phase == "starting" then
    local film = state.kind ~= "shot"                      -- the red dot is for films only
    kalon.show { icon = film and "record.circle" or "camera.viewfinder", color = film and "error" or nil, text = state.count and tostring(state.count) or "",
      click = "record.stop", panel = { button("Cancel", "record.stop") } }
  elseif state.phase == "saving" then
    kalon.show { icon = "record.circle", text = "…", panel = { { type = "note", text = "Saving" } } }
  else
    local rows = { { type = "choice", value = tab, action = "send.tab", items = { { text = "Screenshot", choice = "shot" }, { text = "Record", choice = "film" } } } }
    if tab == "shot" then screenshot(rows) else record(rows) end
    kalon.show { icon = "camera.viewfinder", text = "", panel = rows }
  end
end

kalon.on("tab", function(chosen)
  if chosen ~= "shot" and chosen ~= "film" then return end
  tab = chosen
  show()
  kalon.save { tab = tab }
end)
kalon.on("recording", function(now)                        -- the bar says it once at the start too, so nothing is shown before
  state = now
  if tick then kalon.cancel(tick); tick = nil end
  if state.phase == "recording" then
    since = kalon.now() - (state.seconds or 0)
    tick = kalon.every(1, show)        -- it runs once straight away
  else
    show()
  end
end)
