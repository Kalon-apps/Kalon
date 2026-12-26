local list = kalon.load().list or {}

local function show()
  local left, panel = 0, { { type = "input", text = "Add something…", action = "send.add" } }
  for i, item in ipairs(list) do
    if not item.done then left = left + 1 end
    panel[#panel + 1] = { type = "check", text = item.text, value = item.done and 1 or 0, action = "send.check" .. i }
    kalon.on("check" .. i, function() item.done = not item.done; kalon.save { list = list }; show() end)
  end
  if left < #list then panel[#panel + 1] = { type = "button", text = "Clear what is done", action = "send.clear" } end
  if #list >= 50 then panel[#panel + 1] = { type = "note", text = "The list is full. Clear what is done to add more." } end
  if #list == 0 then panel[#panel + 1] = { type = "note", text = "Nothing to do." } end
  if left == 0 and kalon.settings.hide then kalon.show { panel = panel } else
    kalon.show { icon = left > 0 and "checklist" or "checkmark.circle", text = left > 0 and tostring(left) or "", panel = panel }
  end
end

kalon.on("add", function(text) if #list < 50 then table.insert(list, 1, { text = text, done = false }); kalon.save { list = list } end; show() end)
kalon.on("clear", function()
  local rest = {}
  for _, item in ipairs(list) do if not item.done then rest[#rest + 1] = item end end
  list = rest; kalon.save { list = list }; show()
end)
show()
