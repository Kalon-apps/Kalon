local full = (kalon.settings.minutes or 25) * 60
local left, tick = full, nil

local function show()
  local clock = string.format("%d:%02d", left // 60, left % 60)
  local begun = tick ~= nil or left < full                 -- also when it waits, or is done and nobody has seen that yet
  kalon.show {
    icon = tick and "timer" or "pause.circle", text = begun and clock or "", color = left == 0 and "error" or nil,
    active = tick ~= nil, running = begun,                 -- with only a button in the control center, it is in the bar for as long
    panel = {
      { type = "progress", text = left == 0 and "Done" or clock, value = 1 - left / full },
      { type = "button", text = tick and "Pause" or "Start", action = "send.toggle" },
      { type = "button", text = "Start over", action = "send.reset" },
    },
  }
end
local function stop() if tick then kalon.cancel(tick); tick = nil end end

kalon.on("toggle", function()
  if tick then stop() else
    if left == 0 then left = full end
    left = left + 1                                            -- the timer runs once straight away
    tick = kalon.every(1, function() left = math.floor(left - 1); if left <= 0 then left = 0; stop() end; show() end)
    return
  end
  show()
end)
kalon.on("reset", function() stop(); left = full; show() end)
show()
