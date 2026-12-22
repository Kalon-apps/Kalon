-- Uses GitHub's own command, gh, and the account you signed in to it with. dbar never sees the password.
local function gh(words)
  local out = dbar.run("gh " .. words .. " 2>/dev/null")
  local ok, t = pcall(dbar.json.decode, out)
  return ok and type(t) == "table" and t or nil
end
local function page(url) return (url or ""):gsub("^https://api%.github%.com/repos/", "https://github.com/"):gsub("/pulls/", "/pull/") end

local function show()
  local notes = gh("api 'notifications?per_page=30'")
  if not notes then
    dbar.show { icon = "bell.slash", panel = { { type = "text", text = "GitHub did not answer" }, { type = "note", text = "This needs GitHub's gh command. Install it with: brew install gh. Then sign in with: gh auth login" }, { type = "button", text = "Try again", action = "send.look" } } }
    return
  end
  local reviews = gh("search prs --review-requested=@me --state=open --limit 10 --json title,url,repository") or {}
  local panel = {}
  if #reviews > 0 then panel[1] = { type = "text", text = "Waiting for your review", detail = tostring(#reviews), strong = true } end
  for _, pr in ipairs(reviews) do panel[#panel + 1] = { type = "button", text = pr.title .. "  ·  " .. (pr.repository.name or ""), action = "link." .. pr.url } end
  if #notes > 0 then panel[#panel + 1] = { type = "text", text = "Notifications", detail = tostring(#notes), strong = true } end
  for i, note in ipairs(notes) do
    if i > 15 then break end
    panel[#panel + 1] = { type = "button", text = note.subject.title .. "  ·  " .. note.repository.name, action = "link." .. (note.subject.url and page(note.subject.url) or note.repository.html_url or "https://github.com/notifications") }
  end
  if #panel == 0 then panel[1] = { type = "note", text = "Nothing waits for you." } end
  panel[#panel + 1] = { type = "button", text = "Open GitHub", action = "link.https://github.com/notifications" }
  local count = #notes + #reviews
  if count == 0 and dbar.settings.hide then dbar.show { panel = panel } else dbar.show { icon = count > 0 and "bell.badge.fill" or "bell", text = count > 0 and tostring(count) or "", panel = panel } end
end
dbar.on("look", show)
dbar.every((dbar.settings.minutes or 10) * 60, show)
