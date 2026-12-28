-- Herdr + Ghostty keys. Herdr workspace = Rex session, Herdr tab = client.tab, Herdr pane = pane.

-- omp's input undo is ctrl+- (editor.undo); macOS habit is cmd+z. Rex has no key named "_".
rex.bind("cmd+z", "pane.send_key", { key = "ctrl+-" })

rex.bind("alt+h", "pane.focus.left")
rex.bind("alt+j", "pane.focus.down")
rex.bind("alt+k", "pane.focus.up")
rex.bind("alt+l", "pane.focus.right")

-- Accordion sidebar: switching session opens it and collapses every other session to its header line.
rex.action{
  name = "session_step",
  title = "Switch Session and Collapse the Others",
  args = { direction = "string" },
  run = function(_, args)
    rex.client.queue(args.direction == "previous" and "session.previous" or "session.next")
    rex.client.queue("session.expand")
    rex.client.queue("session.collapse_others")
  end,
}
rex.bind("alt+,", "session_step", { direction = "previous" })
rex.bind("shift+up", "session_step", { direction = "previous" })
rex.bind("alt+.", "session_step", { direction = "next" })
rex.bind("shift+down", "session_step", { direction = "next" })
rex.bind("f2", "session.new")
rex.bind("f8", "session.rename")

rex.bind("ctrl+f2", "pane.split.right")
rex.bind("shift+f2", "pane.split.down")
rex.bind("ctrl+q", "pane.close")
rex.bind("shift+escape", "pane.zoom")

-- Rex's client.tab.goto counts the visible tabs of the whole sidebar; Herdr counted inside the workspace. Tabs of
-- collapsed sessions are not counted, so collapsing every other session first makes "tab N" this session's tab N.
rex.action{
  name = "session_tab_goto",
  title = "Go to Tab in This Session",
  args = { index = "integer" },
  run = function(ctx, args)
    rex.call("session.attach", { session_id = ctx.session_id })   -- a session method needs its session attached
    local view, err = rex.session.view{ session_id = ctx.session_id }
    if not view then error(err) end
    local count = #(view.windows or {})
    local index = args.index < 0 and count or args.index
    if index < 1 or index > count then return end
    rex.client.queue("session.expand")
    rex.client.queue("session.collapse_others")
    rex.client.queue("client.tab.goto", { index = index })
  end,
}
for index = 1, 9 do
  rex.bind("alt+" .. index, "session_tab_goto", { index = index })
  rex.bind("cmd+[Digit" .. index .. "]", "session_tab_goto", { index = index })
end
rex.bind("alt+0", "session_tab_goto", { index = -1 })
-- Replaces the default cmd+[Digit0] client.font.reset.
rex.bind("cmd+[Digit0]", "session_tab_goto", { index = -1 })

-- Ghostty: cmd+n new window, cmd+w close window (Rex defaults: session.new, client.close).
rex.bind("cmd+n", "client.window.new")
rex.bind("cmd+w", "client.window.close")

-- Ghostty passed ctrl+tab to the program; Rex encodes it itself (CSI 9;5u under kitty keys).
rex.unbind("ctrl+tab", "client.tab.next")

-- Herdr's Ctrl+Space prefix chords, as key sequences. The Alt and F-key bindings above stay.
local PREFIX = "ctrl+space>"
rex.bind(PREFIX .. "h", "pane.focus.left")
rex.bind(PREFIX .. "j", "pane.focus.down")
rex.bind(PREFIX .. "k", "pane.focus.up")
rex.bind(PREFIX .. "l", "pane.focus.right")
rex.bind(PREFIX .. "shift+n", "session.new")
rex.bind(PREFIX .. "shift+w", "session.rename")
rex.bind(PREFIX .. "v", "pane.split.right")
rex.bind(PREFIX .. "-", "pane.split.down")
rex.bind(PREFIX .. "x", "pane.close")
rex.bind(PREFIX .. "z", "pane.zoom")
for index = 1, 9 do
  rex.bind(PREFIX .. index, "session_tab_goto", { index = index })
end

-- Herdr's Alt+< / Alt+>: move this session one place in the sidebar.
rex.action{
  name = "session_move_step",
  title = "Move Session Up or Down",
  args = { direction = "string" },
  run = function(ctx, args)
    local sessions = (rex.call("session.list") or {}).sessions or {}
    local i
    for index, s in ipairs(sessions) do if s.session_id == ctx.session_id then i = index end end
    if not i or (args.direction == "previous" and i == 1) or (args.direction ~= "previous" and i == #sessions) then return end
    -- session.move places it before the given session; nil moves it to the end.
    local before = args.direction == "previous" and sessions[i - 1].session_id or (sessions[i + 2] and sessions[i + 2].session_id)
    rex.call("session.attach", { session_id = ctx.session_id })   -- a session method needs its session attached
    local r, err = rex.call("session.move", { session_id = ctx.session_id, before_session_id = before })
    if not r then error(err) end
  end,
}
rex.bind("alt+shift+,", "session_move_step", { direction = "previous" })
rex.bind("alt+shift+.", "session_move_step", { direction = "next" })

-- crewit: chef/crew Rex backend (~/.config/rex/crewit.lua)
local ok, err = pcall(require, "crewit"); if not ok then rex.log("error", "crewit: " .. tostring(err)) end
