-- Shows how much of each AI subscription is used. It never reads a password or a sign-in: it looks at what the programs
-- keep on this Mac about their own limits, or asks the program itself, which then uses the account you signed in to it with.
local home = os.getenv("HOME")
local function quoted(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
local function amount(n) return n >= 1e6 and string.format("%.1fM", n / 1e6) or n >= 1e3 and string.format("%.0fK", n / 1e3) or tostring(n) end
local function capital(s) return (tostring(s or ""):gsub("^%l", string.upper)) end
local function has(program) return kalon.run("command -v " .. program .. " 2>/dev/null") ~= "" end
local function exists(path) local f = io.open(home .. "/" .. path); if f then f:close() end; return f ~= nil end

--- Seconds since 1970, from a number or from "2026-12-29T04:24:37Z".
local function when(t)
  if type(t) ~= "string" then return tonumber(t) end
  local year, month, day, hour, min, sec = t:match("^(%d+)-(%d+)-(%d+)T?(%d*):?(%d*):?(%d*)")
  if not year then return nil end
  local here = os.time { year = year, month = month, day = day, hour = tonumber(hour) or 0, min = tonumber(min) or 0, sec = tonumber(sec) or 0, isdst = false }
  local there = os.date("!*t", here); there.isdst = false
  return here + os.difftime(here, os.time(there))
end
--- One limit. Once its time is over, whatever was noted before no longer counts.
local function window(name, percent, reset)
  percent, reset = tonumber(percent), when(reset)
  if not percent then return nil end
  if reset and reset <= os.time() then percent, reset = 0, nil end
  return { name = name, percent = math.max(0, math.min(100, percent)), reset = reset }
end
local function length(minutes)
  minutes = tonumber(minutes) or 0
  if minutes == 0 then return "Limit" elseif minutes < 1440 then return string.format("%.0f hours", minutes / 60) elseif minutes == 10080 then return "Week"
  elseif minutes >= 40000 then return "Month" else return string.format("%.0f days", minutes / 1440) end
end

-- One entry for each subscription. `find` says whether it is on this Mac; `read` gives { plan =, windows =, extra = other lines }, or nil.
-- To add one, add an entry, and its name to `show` in extension.toml.
local services = {
  {
    id = "claude", name = "Claude", icon = "claude.svg",
    find = function() return exists(".claude.json") end,
    read = function()
      local kept = kalon.json.read(kalon.run("/usr/bin/plutil -extract cachedUsageUtilization json -o - " .. quoted(home .. "/.claude.json") .. " 2>/dev/null")) or {}
      local used, at, windows, extra = kept.utilization or {}, (tonumber(kept.fetchedAtMs) or 0) / 1000, {}, {}
      local all = {}
      for key, name in pairs { five_hour = "5 hours", seven_day = "Week", seven_day_opus = "Week, Opus", seven_day_sonnet = "Week, Sonnet" } do
        if type(used[key]) == "table" then all[name] = window(name, used[key].utilization, used[key].resets_at) end
      end
      -- Claude Code tells its status line the limits after every answer. A status line that keeps them there is fresher.
      local file = io.open(home .. "/.claude/usage/rate-limits.json")
      local line = file and kalon.json.read(file:read("a")) or {}
      if file then file:close() end
      if type(line.rate_limits) == "table" and (tonumber(line.at) or 0) > at then
        at = tonumber(line.at)
        for key, name in pairs { five_hour = "5 hours", seven_day = "Week" } do
          local one = line.rate_limits[key]
          if type(one) == "table" then all[name] = window(name, one.used_percentage, one.resets_at) end
        end
      end
      for _, name in ipairs { "5 hours", "Week", "Week, Opus", "Week, Sonnet" } do windows[#windows + 1] = all[name] end
      local gift = type(used.cedar_ember) == "table" and used.cedar_ember.grants or {}
      for _, one in ipairs(gift) do
        local ends = when(one.ends_at) or 0
        if (tonumber(one.resets_left) or 0) > 0 and one.usable_now and ends > os.time() then
          local name = tostring(one.label or "Free reset"):gsub("%s*%(.-%)", ""):gsub(" for .*$", "")
          extra[#extra + 1] = { text = name, detail = "until " .. tonumber(os.date("%d", ends)) .. os.date(" %b", ends) }
        end
      end
      return { windows = windows, at = at, extra = extra }
    end,
  },
  {
    id = "codex", name = "Codex", icon = "codex.svg",
    find = function() return kalon.run("[ -d " .. quoted(home .. "/.codex/sessions") .. " ] && echo yes") ~= "" end,
    read = function()
      -- Each answer is logged with the limits as they were then. The newest one is looked for from the end of the newest logs.
      local script = [[
        my %at; while (<STDIN>) { chomp; my ($t, $f) = split / /, $_, 2; $at{$f} = $t }
        my $n = 0; for my $f (sort { $at{$b} <=> $at{$a} } keys %at) {
          last if ++$n > 40; open my $h, "<", $f or next; my $size = -s $f; seek $h, $size > 3e6 ? $size - 3e6 : 0, 0; local $/; my $all = <$h>;
          my $i = length $all;
          while (($i = rindex $all, "\"rate_limits\":{", $i) >= 0) {
            my ($d, $e) = (0, $i + 14); do { my $c = substr $all, $e++, 1; $d++ if $c eq "{"; $d-- if $c eq "}" } while $d > 0 && $e < length $all;
            my $one = substr $all, $i + 14, $e - $i - 14; if ($one =~ /"used_percent"/) { print "$at{$f}\n$one"; exit } last if --$i < 0;
          }
        }
      ]]
      local said = kalon.run("/usr/bin/find " .. quoted(home .. "/.codex/sessions") .. " -name '*.jsonl' -mtime -31 -exec /usr/bin/stat -f '%m %N' {} + 2>/dev/null | /usr/bin/perl -e " .. quoted(script))
      local at, text = said:match("^(%d+)\n(.*)$")
      local limits = kalon.json.read(text)
      if not limits then return nil end
      local windows = {}
      for _, key in ipairs { "primary", "secondary" } do
        local one = limits[key]
        if type(one) == "table" then windows[#windows + 1] = window(length(one.window_minutes), one.used_percent, one.resets_at) end
      end
      local credits = type(limits.credits) == "table" and limits.credits.has_credits and limits.credits.balance
      return { plan = capital(limits.plan_type), windows = windows, at = tonumber(at), extra = credits and { { text = "Credits", detail = tostring(credits) } } or nil }
    end,
  },
  {
    id = "antigravity", name = "Antigravity", icon = "antigravity.svg",
    find = function() return has("agy") end,
    read = function()
      local t = kalon.json.read(kalon.run("agy usage --json 2>/dev/null"))
      local groups = t and (t.groups or t.command and t.command.data and t.command.data.groups)
      if type(groups) ~= "table" then return nil end
      local windows, several = {}, 0
      for _, group in ipairs(groups) do if #(group.buckets or {}) > 0 then several = several + 1 end end
      for _, group in ipairs(groups) do
        local buckets = group.buckets or {}
        table.sort(buckets, function(a, b) return (a.window == "5h" and 0 or 1) < (b.window == "5h" and 0 or 1) end)
        for _, one in ipairs(buckets) do
          local name = one.window == "5h" and "5 hours" or one.window == "weekly" and "Week" or capital(one.window or one.name)
          if tonumber(one.remaining_fraction) then
            windows[#windows + 1] = window(several > 1 and name .. ", " .. group.name:gsub(" [Mm]odels$", "") or name, 100 * (1 - one.remaining_fraction), one.reset_time)
          end
        end
      end
      return { windows = windows }
    end,
  },
  {
    id = "copilot", name = "GitHub Copilot", icon = "copilot.svg",
    find = function() return has("gh") end,
    read = function()
      local t = kalon.json.read(kalon.run("gh api /copilot_internal/user 2>/dev/null"))
      if not t or type(t.quota_snapshots) ~= "table" then return nil end
      local windows, used = {}, false
      for _, kind in ipairs { { "premium_interactions", "Premium requests" }, { "chat", "Chat" }, { "completions", "Completions" } } do
        local one = t.quota_snapshots[kind[1]]
        if type(one) == "table" and one.has_quota ~= false and not one.unlimited and tonumber(one.percent_remaining) then
          windows[#windows + 1] = window(kind[2], 100 - one.percent_remaining, t.quota_reset_date)
          used = used or one.percent_remaining < 100
        end
      end
      -- Every GitHub account has a free one. It only counts when it is used.
      if not used and tostring(t.access_type_sku):find("free") then return nil end
      return { plan = capital(t.copilot_plan), windows = windows }
    end,
  },
  {
    id = "grok", name = "Grok", icon = "grok.svg",
    find = function() return has("grok") end,
    read = function()
      local t = kalon.json.read(kalon.run("grok usage --json 2>/dev/null"))
      return t and tonumber(t.usedPercent) and { windows = { window(type(t.period) == "string" and capital(t.period) or "Credits", t.usedPercent, t.resetsAt) } } or nil
    end,
  },
}

-- What was written today, from the logs of Claude Code and Codex.
local read, seen, day = {}, {}, nil

-- The logs are large, so Perl picks out the few numbers. It gets files with the place to start from, and says where it stopped.
local reader = [[
  while (my ($path, $from) = splice @ARGV, 0, 2) {
    open my $file, "<", $path or next; seek $file, $from, 0;
    while (my $line = <$file>) {
      last unless $line =~ /\n\z/; $from += length $line;
      my ($at) = $line =~ /"timestamp":"([^"]+)"/;
      if (index($line, "\"output_tokens\"") >= 0 && $line =~ /"id":"(msg_\w+)"/) {
        my $id = $1; my ($model) = $line =~ /"model":"([^"]+)"/;
        my @n = map { $line =~ /"$_":(\d+)/ ? $1 : 0 } qw(input_tokens cache_creation_input_tokens cache_read_input_tokens output_tokens);
        print join("\t", $id, $at // "", $model // "Claude", $n[0] + $n[1], $n[2], $n[3]), "\n";
      } elsif ($line =~ /"last_token_usage":(\{[^}]*\})/) {
        my $last = $1; my @n = map { $last =~ /"$_":(\d+)/ ? $1 : 0 } qw(input_tokens cached_input_tokens output_tokens);
        print join("\t", "$at @n", $at // "", "Codex", $n[0] > $n[1] ? $n[0] - $n[1] : 0, $n[1], $n[2]), "\n";
      }
    }
    print join("\t", "read", $from, $path), "\n";
  }
]]

local function count()
  local today = os.date("%Y-%m-%d")
  if day ~= today then day, read, seen = today, {}, {} end
  local t = os.date("*t"); local start = os.date("!%Y-%m-%dT%H:%M:%S", os.time { year = t.year, month = t.month, day = t.day, hour = 0 })
  local files = {}
  for size, path in kalon.run("/usr/bin/find " .. quoted(home .. "/.claude/projects") .. " " .. quoted(home .. "/.codex/sessions") .. " -name '*.jsonl' -mtime -1 -exec /usr/bin/stat -f '%z %N' {} + 2>/dev/null"):gmatch("(%d+) ([^\n]+)") do
    if tonumber(size) > (read[path] or 0) then files[#files + 1] = quoted(path) .. " " .. (read[path] or 0) end
  end
  if #files == 0 then return end
  for line in kalon.run("/usr/bin/perl -e " .. quoted(reader) .. " " .. table.concat(files, " ") .. " 2>/dev/null"):gmatch("[^\n]+") do
    local id, at, model, new, again, out = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t?(%d*)\t?(%d*)\t?(%d*)$")
    if id == "read" then read[model] = tonumber(at)
    elseif id and at >= start then                             -- one answer is written several times; the last one counts
      seen[id] = { model = model, new = tonumber(new), again = tonumber(again), out = tonumber(out) }
    end
  end
end


local function tokens(panel)
  count()
  local models, order, all = {}, {}, { new = 0, out = 0, again = 0 }
  for _, one in pairs(seen) do
    if not models[one.model] then models[one.model] = { new = 0, out = 0, again = 0 }; order[#order + 1] = one.model end
    for key in pairs(all) do models[one.model][key] = models[one.model][key] + one[key]; all[key] = all[key] + one[key] end
  end
  table.sort(order, function(a, b) return models[a].out > models[b].out end)
  if panel then
    panel[#panel + 1] = { type = "text", text = "Written today", detail = amount(all.out), strong = true }
    for i, name in ipairs(order) do if i <= 8 then panel[#panel + 1] = { type = "text", text = capital(name:gsub("^claude%-", ""):gsub("%-(%d+)%-(%d%d?)%f[%D].*$", " %1.%2")), detail = amount(models[name].out) } end end
    panel[#panel + 1] = { type = "text", text = "Read", detail = amount(all.new) }
    panel[#panel + 1] = { type = "text", text = "Read again from memory", detail = amount(all.again) }
    panel[#panel + 1] = { type = "note", text = "In tokens, which are pieces of words. From Claude Code and Codex on this Mac." }
  end
  return all.out
end

local function soon(t)
  if not t then return "" end
  local left = t - os.time()
  return os.date("%Y-%m-%d", t) == os.date("%Y-%m-%d") and os.date("%H:%M", t) or left < 6 * 86400 and os.date("%a %H:%M", t) or tostring(tonumber(os.date("%d", t))) .. os.date(" %b", t)
end

local found, open, draw = {}, false, nil
local function look()
  local first = #found == 0
  local skip = {}
  for _, name in ipairs(type(kalon.settings.skip) == "table" and kalon.settings.skip or {}) do skip[tostring(name):lower()] = true end
  local new = {}
  for _, service in ipairs(services) do
    if not skip[service.id] and not skip[service.name:lower()] then
      -- One that changed its ways must not take the others along.
      local ok, now = pcall(function() return service.find() and service.read() end)
      if not ok then print(service.name, now) end
      if ok and now and #now.windows > 0 then now.id, now.name, now.icon = service.id, service.name, service.icon; new[#new + 1] = now end
      -- Some programs take seconds to answer. The first time, nobody waits for the slowest.
      if first and #new > 0 then found = new; draw() end
    end
  end
  found = new
end
function draw()
  local warn, panel, fullest = tonumber(kalon.settings.warn) or 85, {}, nil
  local wanted = kalon.settings.show or "fullest"
  for _, service in ipairs(found) do
    local old = service.at and os.time() - service.at > 3 * 3600 and "seen " .. (os.time() - service.at > 86400 and os.date("%d %b", math.floor(service.at)) or os.date("%H:%M", math.floor(service.at)))
    panel[#panel + 1] = { type = "text", icon = service.icon, text = service.name, detail = old or service.plan or "", strong = true }
    for _, one in ipairs(service.windows) do
      local percent = math.floor(one.percent + 0.5)
      panel[#panel + 1] = { type = "progress", text = one.name, value = one.percent / 100, color = percent >= warn and "error" or nil, detail = percent .. "%" .. (one.reset and "  ·  new " .. soon(one.reset) or "") }
      if (wanted == "fullest" or wanted == service.id) and (not fullest or percent > fullest) then fullest = percent end
    end
    for _, one in ipairs(service.extra or {}) do panel[#panel + 1] = { type = "text", text = one.text, detail = one.detail } end
  end
  if #found == 0 then
    panel[1] = { type = "text", text = "No subscription found", strong = true }
    panel[2] = { type = "note", text = "This finds Claude Code, Codex, Antigravity, GitHub Copilot and Grok, once you have used them on this Mac." }
  end
  local written = (open or wanted == "tokens") and tokens(open and panel or nil)
  panel[#panel + 1] = { type = "button", text = open and "Less" or "What was written today…", action = "send.more" }
  local text = wanted == "tokens" and (written or 0) > 0 and amount(written) or wanted ~= "tokens" and wanted ~= "nothing" and fullest and fullest .. "%" or ""
  kalon.show { icon = "sparkles", text = text, color = fullest and fullest >= warn and "error" or nil, panel = panel }
end
kalon.on("more", function() open = not open; draw() end)
kalon.every((tonumber(kalon.settings.minutes) or 5) * 60, function() look(); draw() end)
