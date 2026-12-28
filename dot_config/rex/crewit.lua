-- crewit.lua — the Herdr verbs chef and crew use, as Rex actions. Loaded by the last line of init.lua: pcall(require, "crewit").
-- Each action returns the JSON `herdr <verb>` prints: {"result":…}, or {"error":{"code":…,"message":…}}.
-- ids: workspace_id = session id, tab_id = window id, pane_id = block id.
local T = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

local function fail(code, message) return { error = { code = code, message = tostring(message or code) }, id = "rex" } end
local function ok(result) return { result = result or {} } end

-- ponytail: every lookup reads the view of every session (≤ 64); upgrade = target.resolve once ids need not cross sessions
local function workspaces()
  local out = {}
  for i, s in ipairs((rex.call("session.list") or {}).sessions or {}) do
    rex.call("session.attach", { session_id = s.session_id })   -- a session method needs its session attached
    out[i] = { workspace_id = s.session_id, number = i, label = s.label, view = rex.call("session.view", { session_id = s.session_id }) or {} }
  end
  return out
end
local function tabs_of(ws)
  local out = {}
  for i, w in ipairs(ws.view.windows or {}) do
    local panes = {}
    for _, layer in ipairs(w.layers or {}) do for _, b in ipairs(layer.blocks or {}) do panes[#panes + 1] = b end end
    out[i] = { tab_id = w.window_id, number = i, label = w.label, panes = panes, window = w }
  end
  return out
end
local function find_workspace(id) for _, ws in ipairs(workspaces()) do if ws.workspace_id == id then return ws end end end
local function find_tab(id)
  for _, ws in ipairs(workspaces()) do for _, t in ipairs(tabs_of(ws)) do if t.tab_id == id then return t, ws end end end
end
local function find_pane(id)
  for _, ws in ipairs(workspaces()) do
    for _, t in ipairs(tabs_of(ws)) do for _, b in ipairs(t.panes) do if b.block_id == id then return b, t, ws end end end
  end
end
local function tab_json(t) return { tab_id = t.tab_id, number = t.number, label = t.label } end
local function block_call(sid, bid, method, args)
  local a = args or {}
  a.session_id, a.block_id = sid, bid
  return rex.block.call(T, method, a)
end

-- state_change_seq: updated_at "2026-11-30T15:45:24.184383+01:00" → 261130154524184 (YYMMDDhhmmss + ms; exact in a Lua number)
-- ponytail: local wall time, so one comparison can be wrong in the hour clocks go back; upgrade = apply the offset
local function seq_of(updated_at)
  local y, mo, d, h, mi, s, f = tostring(updated_at or ""):match("^%d%d(%d%d)%-(%d%d)%-(%d%d)T(%d%d):(%d%d):(%d%d)%.?(%d*)")
  if not y then return 0 end
  return tonumber(y .. mo .. d .. h .. mi .. s .. (f .. "000"):sub(1, 3))
end
-- the agent of a pane: its outermost process named omp; nil when there is none
-- `omp update` renames the running binary to omp.<n>.bak, so an omp started before an update has that name
local function is_omp(name) return name == "omp" or (name or ""):match("^omp%.%d+%..*%.bak$") ~= nil end
local function agent_of(pane, t, ws)
  if pane.creator_name ~= T then return nil end
  local p = block_call(ws.workspace_id, pane.block_id, "process")
  if not p then return nil end
  local procs, omp = { p.foreground }, nil
  for _, a in ipairs(p.ancestors or {}) do procs[#procs + 1] = a end
  for _, pr in ipairs(procs) do if is_omp(pr.name) then omp = pr end end
  if not omp then return nil end
  local status, seq = "unknown", 0
  local r = block_call(ws.workspace_id, pane.block_id, "program_status")
  for _, rec in ipairs(r and r.records or {}) do
    if (rec.id or "") == "" and rec.owner and rec.owner.pid == omp.pid then
      status, seq = (rec.state == "error" and "idle" or rec.state), seq_of(rec.updated_at)
    end
  end
  local name = pane.label
  if name == "shell" then name = nil end
  return { name = name, pane_id = pane.block_id, tab_id = t.tab_id, workspace_id = ws.workspace_id, agent_status = status, state_change_seq = seq }, omp.pid
end
-- target: a pane id, or an agent name within `workspace` → agent, pid, pane, tab, workspace | nil, error
local function find_agent(target, workspace)
  local hits = {}
  for _, ws in ipairs(workspaces()) do
    for _, t in ipairs(tabs_of(ws)) do
      for _, b in ipairs(t.panes) do
        if b.block_id == target or (b.label == target and ws.workspace_id == workspace) then
          local agent, pid = agent_of(b, t, ws)
          if agent then hits[#hits + 1] = { agent, pid, b, t, ws } end
        end
      end
    end
  end
  if #hits == 0 then return nil, fail("agent_not_found", target) end
  if #hits > 1 then return nil, fail("rex_error", "agent name on " .. #hits .. " panes: " .. target) end
  return hits[1][1], hits[1][2], hits[1][3], hits[1][4], hits[1][5]
end
local function text_of(sid, bid, unwrap, trim)
  local r, err = block_call(sid, bid, "format", { format = "text", trim = trim, unwrap = unwrap })
  if not r then return nil, err end
  return r.text or r.data or r.content or ""
end
local function tail(text, n)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  if lines[#lines] == "" then lines[#lines] = nil end
  local from = math.max(1, #lines - (tonumber(n) or #lines) + 1)
  return table.concat(lines, "\n", from, #lines)
end

local function action(name, args, run)
  rex.action{ name = name, title = "crewit: " .. name:gsub("_", " "), category = "crewit", args = args, run = function(ctx, a) return run(a or {}, ctx) end }
end

-- ── workspace metadata (Herdr: workspace report-metadata tokens) and the one owner of the Rex session label ──
-- <HOME>/.omp/rex/workspaces/<session uuid>.json: { label = <the plain label>, shown = <the label last written to Rex>,
--   sources = { [source] = { seq = "<digits>", instance_id = <server.status's>, tokens = { name = value }, expires = { name = <epoch s> } } } }
-- The Rex label is "<coordinator_state_icon> · <label>" (Herdr's sidebar row), or <label> without that token; then " ❓<n>" while a token
--   questions is <n>, digits from 1 on (questions-show.sh: the chef's open blocking questions). Never read back as state.
local function metadata_file(workspace_id)
  return (os.getenv("HOME") or "") .. "/.omp/rex/workspaces/" .. workspace_id:gsub("^session:", "") .. ".json"
end
local function metadata_read(workspace_id)
  local f = io.open(metadata_file(workspace_id), "r")
  local m = f and rex.json.decode(f:read("*a")) or nil
  if f then f:close() end
  m = type(m) == "table" and m or {}
  m.sources = m.sources or {}
  return m
end
local function metadata_write(workspace_id, m)
  local file = metadata_file(workspace_id)
  rex.exec{ "/bin/mkdir", "-p", (file:gsub("/[^/]*$", "")) }
  local f = assert(io.open(file .. ".tmp", "w"))
  f:write(rex.json.encode(m)); f:close()
  os.rename(file .. ".tmp", file)
end
-- Actions share this one Lua state and interleave at every rex.call/rex.exec (observed). Without a lock, a label read before a yield
-- meets a `shown` another action wrote meanwhile, reads as a rename made in Rex, and bakes an emoji into the plain label.
-- ponytail: one lock for every store action, held for one read → label → write; upgrade = one per workspace if lists get slow.
-- A waiter gives up after 5 s with rex_error and frees the lock, so a holder that died mid-yield cannot block the store forever
local metadata_busy = false
local function metadata_locked(run)
  return function(a, ctx)
    local deadline = os.time() + 5
    while metadata_busy do   -- a registered action has no rex.sleep; the exec yields to the holder
      if os.time() > deadline then metadata_busy = false; return fail("rex_error", "crewit: workspace store busy for 5 s") end
      rex.exec{ "/bin/sleep", "0.01" }
    end
    metadata_busy = true
    local ran, r = pcall(run, a, ctx)
    metadata_busy = false
    if not ran then error(r, 0) end   -- the caller still sees the failure
    return r
  end
end
local instance   -- this server's instance_id: tokens reported to an earlier server are not shown (a restarted agent reports again)
local function instance_id()
  instance = instance or (rex.call("server.status") or {}).instance_id or ""
  return instance
end
local function tokens_of(m)   -- every source's tokens; expired ones, and the ones an earlier server took, left out
  local out, now = {}, os.time()
  for _, src in pairs(m.sources) do
    if src.instance_id == instance_id() then
    for name, value in pairs(src.tokens or {}) do
      local e = src.expires and src.expires[name]
      if not e or e > now then out[name] = value end
    end
    end
  end
  return out
end
local function label_of(m)
  local tokens = tokens_of(m)
  local icon, n, label = tokens.coordinator_state_icon, tokens.questions, m.label
  if icon and icon ~= "" then label = icon .. " · " .. label end
  if type(n) == "string" and n:match("^[1-9]%d*$") then label = label .. " ❓" .. n end
  return label
end
-- writes the Rex label when it is not what label_of says. A Rex label that is not the one written last was renamed in Rex: it is the new plain label
-- ponytail: Rex saves a label within 0.2 s (measured); a kill -9 sooner restores the label before, which then reads as a rename made in Rex; `chef name` repairs it
local function label_show(ws, m)
  local before = rex.json.encode(m)
  if m.label == nil or (m.shown ~= nil and ws.label ~= m.shown) then m.label = ws.label end
  local want = label_of(m)
  if ws.label ~= want then
    local r, err = rex.call("session.set_label", { session_id = ws.workspace_id, label = want })
    if not r then return nil, err end
  end
  if next(m.sources) ~= nil or m.shown ~= nil or want ~= m.label then m.shown = want end
  if m.shown ~= nil and rex.json.encode(m) ~= before then metadata_write(ws.workspace_id, m) end
  return true
end
local function seq_newer(a, b)   -- decimal strings: the extension's --seq is Date.now() * 1000 (16 digits); never turned into a Lua number
  a, b = tostring(a), tostring(b)
  if #a ~= #b then return #a > #b end
  return a > b
end

-- ── workspace ──
action("workspace_list", {}, metadata_locked(function()
  local out = {}
  for i, ws in ipairs(workspaces()) do
    local m = metadata_read(ws.workspace_id)
    label_show(ws, m)   -- an expired token, or a rename made in Rex, is settled here (at every workspace list; chef status and chef workspaces each make one)
    out[i] = { workspace_id = ws.workspace_id, number = ws.number, label = m.label or ws.label, tokens = tokens_of(m) }
  end
  return ok{ workspaces = out }
end))
action("workspace_get", { workspace = "string" }, metadata_locked(function(a)
  local ws = find_workspace(a.workspace)
  if not ws then return fail("workspace_not_found", a.workspace) end
  local m = metadata_read(ws.workspace_id)
  label_show(ws, m)
  return ok{ workspace = { workspace_id = ws.workspace_id, number = ws.number, label = m.label or ws.label, tokens = tokens_of(m) } }
end))
action("workspace_report_metadata", { workspace = "string", source = "string", seq = "string?", tokens = "object?", clear_tokens = "array?", ttl_ms = "integer?" }, metadata_locked(function(a)
  local ws = find_workspace(a.workspace)
  if not ws then return fail("workspace_not_found", a.workspace) end
  local m = metadata_read(ws.workspace_id)
  local src = m.sources[a.source] or { tokens = {}, expires = {} }
  if src.instance_id ~= instance_id() then src = { tokens = {}, expires = {}, instance_id = instance_id() } end
  if a.seq and src.seq and not seq_newer(a.seq, src.seq) then return ok() end   -- Herdr ignores a report whose --seq is not newer
  src.seq = a.seq or src.seq
  for name, value in pairs(a.tokens or {}) do
    src.tokens[name] = value
    src.expires[name] = a.ttl_ms and (os.time() + math.ceil(a.ttl_ms / 1000)) or nil
  end
  for _, name in ipairs(a.clear_tokens or {}) do src.tokens[name] = nil; src.expires[name] = nil end
  m.sources[a.source] = src
  if m.shown == nil then m.shown = ws.label; m.label = ws.label end
  local r, err = label_show(ws, m)
  if not r then return fail("rex_error", err) end
  metadata_write(ws.workspace_id, m)
  return ok()
end))
action("workspace_create", { cwd = "string", label = "string" }, function(a)
  local r, err = rex.call("session.create", { label = a.label,
    initial_windows = { { layout = { block = { flavor = SHELL, options = { cwd = a.cwd } } } } } })
  if not r then return fail("rex_error", err) end
  local w = r.initial_windows[1]
  return ok{ workspace = { workspace_id = r.session_id }, tab = { tab_id = w.window_id }, root_pane = { pane_id = w.block_ids[1] } }
end)
action("workspace_rename", { workspace = "string", label = "string" }, metadata_locked(function(a)
  local ws = find_workspace(a.workspace)
  if not ws then return fail("workspace_not_found", a.workspace) end
  local m = metadata_read(ws.workspace_id)
  m.label, m.shown = a.label, ws.label
  local r, err = label_show(ws, m)
  if not r then return fail("rex_error", err) end
  metadata_write(ws.workspace_id, m)
  return ok()
end))
action("workspace_close", { workspace = "string" }, metadata_locked(function(a)
  if not find_workspace(a.workspace) then return fail("workspace_not_found", a.workspace) end
  local r, err = rex.call("session.destroy", { session_id = a.workspace })
  if not r then return fail("rex_error", err) end
  os.remove(metadata_file(a.workspace))
  return ok()
end))
local function move(id, before)
  rex.call("session.attach", { session_id = id })
  return rex.call("session.move", { session_id = id, before_session_id = before })
end
action("workspace_move", { workspace_id = "string", insert_index = "integer" }, function(a)   -- Herdr socket request workspace.move
  local list, before = workspaces(), nil
  if not find_workspace(a.workspace_id) then return fail("workspace_not_found", a.workspace_id) end
  local others = {}
  for _, ws in ipairs(list) do if ws.workspace_id ~= a.workspace_id then others[#others + 1] = ws end end
  if others[a.insert_index + 1] then before = others[a.insert_index + 1].workspace_id end
  local r, err = move(a.workspace_id, before)
  if not r then return fail("rex_error", err) end
  return ok()
end)
action("workspace_move_block", { workspace_ids = "array", before_workspace_id = "string?" }, function(a)   -- Herdr socket request workspace.move_block
  for _, id in ipairs(a.workspace_ids) do
    local r, err = move(id, a.before_workspace_id)
    if not r then return fail("rex_error", err) end
  end
  return ok()
end)

-- ── tab ──
action("tab_create", { workspace = "string", cwd = "string", label = "string" }, function(a)
  if not find_workspace(a.workspace) then return fail("workspace_not_found", a.workspace) end
  local r, err = rex.call("session.new_window", { session_id = a.workspace, window_label = a.label, focus = false,
    layout = { block = { flavor = SHELL, options = { cwd = a.cwd } } } })
  if not r then return fail("rex_error", err) end
  local t = find_tab(r.window_id)
  return ok{ tab = t and tab_json(t) or { tab_id = r.window_id }, root_pane = { pane_id = r.block_ids[1] } }
end)
action("tab_get", { tab = "string" }, function(a)
  local t = find_tab(a.tab)
  if not t then return fail("tab_not_found", a.tab) end
  return ok{ tab = tab_json(t) }
end)
action("tab_list", { workspace = "string" }, function(a)
  local ws = find_workspace(a.workspace)
  if not ws then return fail("workspace_not_found", a.workspace) end
  local out = {}
  for i, t in ipairs(tabs_of(ws)) do out[i] = tab_json(t) end
  return ok{ tabs = out }
end)
action("tab_rename", { tab = "string", label = "string" }, function(a)
  local t, ws = find_tab(a.tab)
  if not t then return fail("tab_not_found", a.tab) end
  local r, err = rex.call("session.set_window_label", { session_id = ws.workspace_id, window_id = a.tab, label = a.label })
  if not r then return fail("rex_error", err) end
  return ok()
end)
action("tab_close", { tab = "string" }, function(a)
  local t, ws = find_tab(a.tab)
  if not t then return fail("tab_not_found", a.tab) end
  local r, err = rex.call("session.close_window", { session_id = ws.workspace_id, window_id = a.tab })
  if not r then return fail("rex_error", err) end
  return ok()
end)

-- ── pane ──
action("pane_get", { pane = "string" }, function(a)
  local b, t, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local p = block_call(ws.workspace_id, b.block_id, "process")
  return ok{ pane = { pane_id = b.block_id, tab_id = t.tab_id, workspace_id = ws.workspace_id, cwd = p and p.foreground and p.foreground.cwd or nil } }
end)
action("pane_list", { workspace = "string" }, function(a)
  local ws = find_workspace(a.workspace)
  if not ws then return fail("workspace_not_found", a.workspace) end
  local out = {}
  for _, t in ipairs(tabs_of(ws)) do for _, b in ipairs(t.panes) do out[#out + 1] = { pane_id = b.block_id, tab_id = t.tab_id } end end
  return ok{ panes = out }
end)
action("pane_split", { pane = "string", direction = "string", ratio = "number?", cwd = "string" }, function(a)
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local r, err = rex.call("session.new_split", { session_id = ws.workspace_id, anchor_id = a.pane, side = "after", focus = false,
    direction = (a.direction == "down") and "vertical" or "horizontal", ratio = 1 - (a.ratio or 0.5),
    layout = { block = { flavor = SHELL, options = { cwd = a.cwd } } } })
  if not r then return fail("rex_error", err) end
  return ok{ pane = { pane_id = r.block_ids[1] } }
end)
action("pane_close", { pane = "string" }, function(a)
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local r, err = rex.call("block.close", { session_id = ws.workspace_id, block_id = a.pane })
  if not r then return fail("rex_error", err) end
  return ok()
end)
action("pane_rename", { pane = "string", label = "string" }, function(a)
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local r, err = rex.call("session.set_block_label", { session_id = ws.workspace_id, block_id = a.pane, label = a.label })
  if not r then return fail("rex_error", err) end
  return ok()
end)
action("pane_layout", { pane = "string" }, function(a)
  local b, t = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  return ok{ layout = t.window }
end)
action("pane_process_info", { pane = "string" }, function(a)
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local p, err = block_call(ws.workspace_id, b.block_id, "process")
  if not p then return fail("rex_error", err) end
  local procs, out = { p.foreground }, {}
  for _, x in ipairs(p.ancestors or {}) do procs[#procs + 1] = x end
  for _, pr in ipairs(procs) do
    local r = rex.exec{ "/bin/ps", "-o", "args=", "-p", tostring(pr.pid) }   -- Rex never returns the other arguments
    out[#out + 1] = { pid = pr.pid, name = pr.name, argv0 = pr.argv0, argv = { r and r.ok and (r.stdout:gsub("%s+$", "")) or pr.argv0 } }
  end
  return ok{ process_info = { pane_id = b.block_id, foreground_processes = out } }
end)
action("pane_read", { pane = "string", source = "string", lines = "integer?" }, function(a)
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local visible = a.source == "visible"
  local text, err = text_of(ws.workspace_id, b.block_id, a.source == "recent-unwrapped", not visible)
  if not text then return fail("rex_error", err) end
  local n = a.lines
  if visible then n = (block_call(ws.workspace_id, b.block_id, "size") or {}).rows end
  return ok{ text = tail(text, n) }
end)

action("pane_run", { pane = "string", command = "string" }, function(a)   -- types the command and Enter
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local r, err = block_call(ws.workspace_id, b.block_id, "write", { data = a.command .. "\r" })
  if not r then return fail("rex_error", err) end
  return ok()
end)
action("pane_send_text", { pane = "string", text = "string" }, function(a)   -- literal text, no Enter
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local r, err = block_call(ws.workspace_id, b.block_id, "write", { data = a.text })
  if not r then return fail("rex_error", err) end
  return ok()
end)

-- ── agent ──
action("agent_list", {}, function()
  local out = {}
  for _, ws in ipairs(workspaces()) do
    for _, t in ipairs(tabs_of(ws)) do
      for _, b in ipairs(t.panes) do local agent = agent_of(b, t, ws); if agent then out[#out + 1] = agent end end
    end
  end
  return ok{ agents = out }
end)
action("agent_get", { target = "string", workspace = "string?" }, function(a)
  local agent, pid = find_agent(a.target, a.workspace)
  if not agent then return pid end
  -- ponytail: lsof of the open session file; upgrade = an omp extension that writes agent_session_path keyed by REX_BLOCK
  -- macOS has lsof in /usr/sbin, Linux in /usr/bin: rex.exec returns nil when the program is not there
  local r = rex.exec{ "/usr/sbin/lsof", "-a", "-p", tostring(pid), "-Fn" } or rex.exec{ "/usr/bin/lsof", "-a", "-p", tostring(pid), "-Fn" }
  for line in ((r and r.stdout) or ""):gmatch("[^\n]+") do
    local path = line:match("^n(.*/sessions/[^/]+/[^/]+%.jsonl)$")
    if path and not agent.agent_session then agent.agent_session = { value = path } end
  end
  return ok{ agent = agent }
end)
action("agent_read", { target = "string", workspace = "string?", lines = "integer?" }, function(a)
  local agent, err, b, _, ws = find_agent(a.target, a.workspace)
  if not agent then return err end
  local text, terr = text_of(ws.workspace_id, b.block_id, true, true)
  if not text then return fail("rex_error", terr) end
  return ok{ text = tail(text, a.lines) }
end)
action("agent_prompt", { target = "string", workspace = "string?", text = "string" }, function(a)   -- pastes; the caller sends Enter
  local agent, err, b, _, ws = find_agent(a.target, a.workspace)
  if not agent then return err end
  if agent.agent_status == "blocked" then return fail("agent_blocked", a.target) end   -- before any input, as Herdr
  local r, perr = rex.call("block.event", { session_id = ws.workspace_id, block_id = b.block_id, event = { type = "paste", payload = { text = a.text } } })
  if not r then return fail("rex_error", perr) end
  return ok{ pane_id = b.block_id }
end)

-- The two actions below wait, and the configuration file has no rex.wait / rex.sleep: they run only as
--   rex do <this file> --action <name> --args <json>
local function need_script() if not rex.sleep then return fail("rex_error", "runs only as: rex do crewit.lua --action <name>") end end
-- waits until the agent's status is one of states → agent | "gone" | "timeout". start: an absent agent is waited for, not gone
local function wait_agent(target, workspace, states, timeout_ms, start)
  local want, deadline = {}, os.time() + (timeout_ms or 0) / 1000
  for _, s in ipairs(states) do want[s] = true end
  while true do
    local agent = find_agent(target, workspace)
    if agent and want[agent.agent_status] then return agent end
    if not agent and not start then return "gone" end
    local left = deadline - os.time()
    if timeout_ms and left <= 0 then return "timeout" end
    rex.sleep(1)   -- every pass reads every session; at most one pass a second
  end
end
action("agent_wait", { target = "string", workspace = "string?", states = "array", timeout = "integer?" }, function(a)
  local e = need_script(); if e then return e end
  local r = wait_agent(a.target, a.workspace, a.states, a.timeout, false)
  if r == "gone" then return fail("agent_not_found", a.target) end
  if r == "timeout" then return fail("timeout", a.target) end
  return ok{ agent = r }
end)
action("agent_start", { name = "string", pane = "string", timeout = "integer", command = "string" }, function(a)
  local e = need_script(); if e then return e end
  local b, _, ws = find_pane(a.pane)
  if not b then return fail("pane_not_found", a.pane) end
  local p = block_call(ws.workspace_id, b.block_id, "process")
  local anc = p and p.ancestors or {}
  -- at its interactive shell prompt: the foreground process is the block's shell (no ancestor but the child)
  if not p or not p.foreground or #anc > 1 or (#anc == 1 and not (p.child and anc[1].pid == p.child.pid)) then
    return fail("agent_pane_busy", a.pane)
  end
  local r, err = rex.call("session.set_block_label", { session_id = ws.workspace_id, block_id = a.pane, label = a.name })
  if not r then return fail("rex_error", err) end
  r, err = block_call(ws.workspace_id, a.pane, "write", { data = a.command .. "\r" })
  if not r then return fail("rex_error", err) end
  local w = wait_agent(a.pane, nil, { "idle", "working", "blocked", "done" }, a.timeout, true)
  if w == "timeout" then return fail("timeout", a.name) end
  return ok()
end)

-- chef_exec, chef_exec_wait: the chef of this machine, run for a chef on another host (chef's forward, C-H4). An action has 30 s to finish and stops what it
--   started when it returns, so chef_exec starts the chef detached and returns its job dir at once; chef_exec_wait reads the result, at most 20 s per call.
-- Job dir <HOME>/.omp/rex/chef/exec/<job>/: f<i> (the files' text), pid, stdout, stderr, code (written last, by mv). argv is passed as a list: no shell reads it.
-- ponytail: a job dir that nobody waits for to the end is never removed; upgrade = remove the dirs older than a day in chef_exec
local function exec_dir() return (os.getenv("HOME") or "") .. "/.omp/rex/chef/exec" end
local function slurp(path) local f = io.open(path, "r"); if not f then return nil end; local s = f:read("*a"); f:close(); return s end
-- files[<1-based index into argv>] = a file's text: written to <job>/f<index>, whose path replaces that argument
action("chef_exec", { argv = "array", forwarded = "string", files = "object?" }, function(a)
  local chef = (os.getenv("HOME") or "") .. "/.omp/agent/skills/chef/bin/chef"
  local x = rex.exec{ "/bin/sh", "-c", 'test -x "$1"', "sh", chef }
  if not (x and x.ok) then return fail("host_not_installed", chef .. " is not an executable file") end
  rex.exec{ "/bin/mkdir", "-p", exec_dir() }
  local m = rex.exec{ "/usr/bin/mktemp", "-d", exec_dir() .. "/XXXXXXXX" }
  if not (m and m.ok) then return fail("rex_error", "chef_exec: no job dir: " .. tostring(m and m.stderr)) end
  local job = m.stdout:gsub("%s+$", "")
  local argv = { "/bin/sh", "-c", 'J=$1; shift; "$@" </dev/null >"$J/stdout" 2>"$J/stderr"; echo $? >"$J/code.tmp"; mv "$J/code.tmp" "$J/code"', "sh", job, chef }
  local n = #argv   -- argv[n + i] is the chef's argument i
  for i, w in ipairs(a.argv) do argv[n + i] = tostring(w) end
  for k, text in pairs(a.files or {}) do
    local i = tonumber(k)
    if i and argv[n + i] then
      local path = job .. "/f" .. i
      local f = assert(io.open(path, "w"))
      f:write(tostring(text)); f:close()
      argv[n + i] = path
    end
  end
  local h, err = rex.exec.start(argv, { detach = true, env = { CREWIT_MULTIPLEXER = "rex", CHEF_FORWARDED = a.forwarded, REX_BLOCK = false, CREWIT_REX_HOST = false, CREWIT_REX_TIMEOUT = false } })
  if not h then rex.exec{ "/bin/rm", "-rf", job }; return fail("host_not_installed", err) end
  local f = assert(io.open(job .. "/pid", "w"))
  f:write(tostring(h.pid)); f:close()
  return ok{ job = job }
end)
-- job = a dir chef_exec returned (a direct child of the exec dir, else rex_error). Looks for <job>/code every 1 s for min(seconds, 20) s:
--   there → {done = true, code, stdout, stderr} and the job dir removed; the chef's shell gone without it → the same with code -1; else {done = false}
action("chef_exec_wait", { job = "string", seconds = "number" }, function(a)
  local pre, job = exec_dir() .. "/", a.job
  local name = job:sub(#pre + 1)
  if job:sub(1, #pre) ~= pre or not name:match("^[%w_-][%w._-]*$") then return fail("rex_error", "chef_exec_wait: not a job dir: " .. job) end
  local deadline = os.time() + math.max(0, math.min(a.seconds, 20))
  local function result(code, note)
    local r = { done = true, code = code, stdout = slurp(job .. "/stdout") or "", stderr = (slurp(job .. "/stderr") or "") .. (note or "") }
    rex.exec{ "/bin/rm", "-rf", job }
    return ok(r)
  end
  while true do
    local code = slurp(job .. "/code")
    if code then return result(tonumber(code) or -1) end
    local pid = slurp(job .. "/pid")
    if not pid then return fail("rex_error", "chef_exec_wait: no job " .. job) end
    local alive = rex.exec{ "/bin/sh", "-c", 'kill -0 "$1" 2>/dev/null', "sh", (pid:gsub("%s+$", "")) }
    if not (alive and alive.ok) then
      code = slurp(job .. "/code")   -- it may have written its code just before it ended
      return result(tonumber(code or "") or -1, code and "" or "chef_exec: the chef ended without an exit status\n")
    end
    if os.time() >= deadline then return ok{ done = false } end
    rex.exec{ "/bin/sleep", "1" }   -- a registered action has no rex.sleep; the exec yields
  end
end)

-- omp resumes its own session after a server restart (extensions/rex-omp-agent-state.ts reports the command, OSC 7577)
-- Rex records the resolved executable path, so the rule names it: ~/.bun/bin/omp on the Mac, ~/.local/bin/omp on another host
local home = assert(os.getenv("HOME"))
local omp = "omp"
for _, path in ipairs({ home .. "/.bun/bin/omp", home .. "/.local/bin/omp" }) do
  local f = io.open(path, "r")
  if f then f:close(); omp = path; break end
end
if omp == "omp" then rex.log("warn", "crewit: no omp executable found; resume rule names bare omp and will not match") end
rex.set("resume.trust.omp", {
  command = { omp, "--restore", rex.match.under(home .. "/.omp/agent/sessions") },
  flags = {
    ["--model"] = { "keep", values = 1 }, ["--thinking"] = { "keep", values = 1 }, ["--worker"] = "keep",
    ["--restore"] = { "drop", values = 1 }, ["--resume"] = { "drop", values = 1 }, ["-r"] = { "drop", values = 1 },
    ["--continue"] = "drop", ["-c"] = "drop",
  },
})
