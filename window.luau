--!strict
-- Agent tab status for Tern: every agent's state on its tab in Tern's own tab list, across all
-- sessions and hosts, plus jumps to the agents that need you.
-- Tab colors are session state, so every window and the phone show them; only a desktop window
-- paints them.

local format = require("./format")
local agents = require("./agents")

local MOBILE = tern.runtime.os == "ios" or tern.runtime.os == "android"
local POLL_MS = 1000

-- A tab takes the color of its most urgent agent: orange 답변 필요, red 실패, green 완료, blue 작업 중,
-- then purple for one marked to look at later. `tabs.css` gives a row in one of these colors a
-- slim bar in it, tints the active row and pulses a working agent's dot. A mark to look at first
-- leaves the color to the state and shows on the row's title and folder line instead.
local COLOR: { [agents.State]: TabColor } = { waiting = "orange", failed = "red", done = "green", working = "blue" }
local RANK: { [agents.State]: number } = { waiting = 1, failed = 2, done = 3, working = 4 }
local LATER_COLOR: TabColor = "purple"
local LATER_RANK = 5
local OUR_COLORS: { [string]: boolean } = { orange = true, red = true, green = true, blue = true, purple = true }

local WORD: { [agents.State]: string } = {
	waiting = "답변 필요", failed = "실패", done = "완료", working = "작업 중", idle = "대기", exited = "종료됨",
}
local ICON: { [agents.State]: string } = {
	waiting = "help", failed = "x-circle", done = "check", working = "activity", idle = "app-omp", exited = "stop",
}

local scheduled = false
local status_segments: { StatusSegment }? = nil
local status_key = ""

local function enabled(): boolean
	return not MOBILE and tern.kv.get("enabled") ~= false
end

local function set_status(snap: agents.Snapshot)
	local key = snap.urgent .. ":" .. snap.waiting .. ":" .. snap.failed .. ":" .. snap.done .. ":" .. snap.working .. ":" .. snap.later
	if key == status_key then
		return
	end
	status_key = key
	local segs: { StatusSegment } = {}
	if snap.urgent > 0 then
		table.insert(segs, { text = "우선 " .. snap.urgent, icon = "flame", tone = "error", command = "plugin.agent-tabs.jump_urgent" })
	end
	if snap.waiting > 0 then
		table.insert(segs, { text = "답변 " .. snap.waiting, icon = "help", tone = "warn", command = "plugin.agent-tabs.jump_waiting" })
	end
	if snap.failed > 0 then
		table.insert(segs, { text = "실패 " .. snap.failed, icon = "x-circle", tone = "error", command = "plugin.agent-tabs.jump_failed" })
	end
	if snap.done > 0 then
		table.insert(segs, { text = "완료 " .. snap.done, icon = "check", tone = "ok", command = "plugin.agent-tabs.jump_done" })
	end
	if snap.working > 0 then
		table.insert(segs, { text = "작업 " .. snap.working, icon = "activity", tone = "accent", command = "plugin.agent-tabs.jump_working" })
	end
	if snap.later > 0 then
		table.insert(segs, { text = "나중에 " .. snap.later, icon = "clock", tone = "muted", command = "plugin.agent-tabs.jump_later" })
	end
	status_segments = if #segs > 0 then segs else nil
	tern.chrome.refresh()
end

-- The `agents` widget (the user places it: palette › Edit widgets…): how many agents need you, in
-- the tone of the most urgent, and a card listing every agent as the picker does, each with
-- buttons to go to it and to mark it. `refresh` builds the view; `render` only hands it out, as a
-- formatter must.
local CARD_ROWS = 32
local CARD_TEXT = 200
local TONE: { [agents.State]: string } = { waiting = "warn", failed = "error", done = "ok", working = "accent" }
local widget_view: WidgetView? = nil
local widget_key = ""

-- `s` cut to `n` characters, its last one an ellipsis when cut.
local function clip(s: string, n: number): string
	local len = utf8.len(s)
	if not len then
		return s:sub(1, n)
	end
	if len <= n then
		return s
	end
	return s:sub(1, (utf8.offset(s, n) :: number) - 1) .. "…"
end

local function set_widget(snap: agents.Snapshot)
	local card: { WidgetCardRow } = {}
	for _, r in agents.ordered(snap) do
		if #card == CARD_ROWS then
			break
		end
		local where = if r.session then snap.sessions[r.session] else "숨긴 칸"
		table.insert(card, {
			id = format.id(r.pane),
			-- The card is narrow and cuts a row's label short, so the state leads the text instead.
			text = clip(
				(if r.urgent then "우선 · " elseif r.later then "나중에 · " else "")
					.. WORD[r.state] .. " · " .. r.title .. " · " .. (where or ""),
				CARD_TEXT
			),
			tone = TONE[r.state] or "muted",
			actions = {
				{ id = "go", label = "이동" },
				{ id = "urgent", label = if r.urgent then "우선 해제" else "우선" },
				{ id = "later", label = if r.later then "나중에 해제" else "나중에" },
			},
		})
	end
	-- The text counts the agents ⌘⌥⇧A walks through (waiting, failed, finished); with none, the
	-- agents marked 우선; else every agent. It has no `command`, so a click opens the card as
	-- resting the pointer does (the status segments beside it jump on a click).
	local need = snap.waiting + snap.failed + snap.done
	local text, tone
	if need > 0 then
		text = "확인 " .. need
		tone = if snap.failed > 0 then "error" elseif snap.waiting > 0 then "warn" else "ok"
	elseif snap.urgent > 0 then
		text, tone = "우선 " .. snap.urgent, "error"
	else
		text = "에이전트 " .. #snap.rows
		tone = if snap.working > 0 then "accent" else "muted"
	end
	local view: WidgetView = {
		text = text,
		tone = tone,
		title = if #snap.rows == 0 then "열린 에이전트가 없어요" else nil,
		card = if #card > 0 then card else nil,
	}
	local key = tern.json.encode(view)
	if key == widget_key then
		return
	end
	widget_key = key
	widget_view = view
	tern.chrome.refresh()
end

-- Colors this plugin set, by tab id. Every window's VM shares this map.
local function painted(): { [string]: TabColor }
	local p = tern.kv.get("painted")
	return if type(p) == "table" then p :: any else {}
end

-- Tabs this VM has seen. Another window shows other sessions, so an entry for a tab missing here
-- goes only if this VM saw that tab; pruning every unseen tab would wipe the other windows'
-- entries, and their colors would then read as the user's and never clear.
local known_tabs: { [string]: boolean } = {}

local function clean(value: TabColor?): TabColor?
	return if (value :: any) == tern.json.null then nil else value
end

-- Writes `changes` (tab id -> color, false to drop) into the shared map, read again first so a
-- write by another window since this pass started is kept.
local function save_painted(changes: { [string]: TabColor | false })
	if next(changes) == nil then
		return
	end
	local m = painted()
	for id, c in changes do
		m[id] = if c == false then nil :: any else c
	end
	tern.kv.set("painted", m)
end

-- Gives every tab this window sees its most urgent agent's color, or none when `on` is false.
-- A tab is ours while it has no color, or one of our colors where we gave it one: another window
-- may have repainted it and the new color not reached this one yet, so a color we gave it before
-- is still ours. Any other color is the user's, and the tab is left alone. While a remote host is
-- not connected its tabs are out of sight and keep their entries, so their colors are still known
-- as ours when they come back; once every host is connected, a tab this VM saw and no longer sees
-- is a closed one and its entry goes.
local function paint(cx: WindowCx, snap: agents.Snapshot?, on: boolean)
	local want: { [number]: TabColor } = {}
	if snap and on then
		local best: { [number]: number } = {}
		for _, r in snap.rows do
			local tab = r.tab
			local rank = RANK[r.state] or (if r.later then LATER_RANK else nil)
			if tab and rank and rank < (best[tab] or math.huge) then
				best[tab] = rank
				want[tab] = COLOR[r.state] or LATER_COLOR
			end
		end
	end
	local mine = painted()
	local changes: { [string]: TabColor | false } = {}
	local seen: { [string]: boolean } = {}
	local tabs: { TabInfo } = if snap then snap.tabs else cx.session:tabs()
	for _, t in tabs do
		local id = format.id(t.id)
		seen[id] = true
		local cur = clean(t.color)
		local ours = mine[id]
		local owned = cur == nil or (ours ~= nil and OUR_COLORS[cur :: string] == true)
		local w: TabColor? = if owned then want[t.id] else nil
		if owned and cur ~= w then
			cx.layout:color_tab(t.id, w)
		end
		if ours ~= w then
			changes[id] = w or false
		end
	end
	if snap and snap.complete then
		for id in known_tabs do
			if not seen[id] then
				known_tabs[id] = nil
				if mine[id] ~= nil then
					changes[id] = false
				end
			end
		end
	end
	for id in seen do
		known_tabs[id] = true
	end
	save_painted(changes)
end

-- Anchor the subtitle on the icon stack: its first chip identifies the tab by pane,
-- but only some chips have a glyph layer, and SVG icons cannot render generated text.
local folders_css = ""

local function css_string(s: string): string
	local escaped = string.gsub(s, '[\\"]', "\\%0")
	return '"' .. (string.gsub(escaped, "%c", " ")) .. '"'
end

local function set_folders(snap: agents.Snapshot)
	local labels: { [number]: { folder: string?, parents: string?, count: number } } = {}
	for _, t in snap.tabs do
		local folder, parents = format.folder(t.cwd or "")
		labels[t.id] = { folder = folder, parents = parents, count = t.panes }
	end
	local urgent_tab: { [number]: boolean } = {}
	for _, r in snap.rows do
		if r.urgent and r.tab then
			urgent_tab[r.tab] = true
		end
	end
	local rules: { string } = {}
	for id, p in snap.panes do
		local label = p.tab and labels[p.tab]
		if not label then
			continue
		end
		local subtitle, parents = label.folder, label.parents
		local urgent = p.tab ~= nil and urgent_tab[p.tab] == true
		local row = "#sidebar .tn-vt .nav-row"
		local chip = '.tn-dk-c.d0[data-pane="' .. format.dom_id(id) .. '"]'
		-- Unlike the sidebar, the native hover card lists each split separately.
		if p.cwd and p.cwd ~= "" then
			local tip = ".tbc .tbc-pane:has(" .. chip .. ") .tbc-label::after"
			table.insert(rules, tip .. "{content:" .. css_string(p.cwd) .. "}")
		end
		local tab = row .. ":has(> .tn-dk.row > " .. chip .. ")"
		local target = tab .. " > .tn-dk.row"
		if urgent then
			table.insert(rules, tab .. ' .lbl{--priority-star:"★";margin-left:-19px;padding-left:19px}')
			table.insert(rules, tab .. ':not(.drop):not(.picked){background:rgb(236 169 25 / 12%)}')
			table.insert(rules, tab .. '.on:not(.drop):not(.picked){background:rgb(236 169 25 / 23%)}')
		end
		if label.count > 1 then
			table.insert(rules, target .. "{--split-lift:-8px}")
			table.insert(rules, tab .. '::after{content:"◫ ' .. label.count .. '"}')
		end
		if parents then
			table.insert(rules, target .. "::before{content:" .. css_string(parents .. "/") .. "}")
		end
		if subtitle then
			table.insert(rules, target .. "::after{content:" .. css_string(subtitle) .. "}")
		end
	end
	-- Pane order is a map's: sorted, an unchanged set of folders gives the same sheet.
	table.sort(rules)
	local css = table.concat(rules, "\n")
	if css ~= folders_css then
		folders_css = css
		tern.css("folders", css)
	end
end

-- The vertical tab list's width. Tern has no setting or handle for it; its sheets size the list
-- (and move the panes beside it) by `--vt-w` on `:root`, 236px, and a plugin sheet comes after
-- them, so a `:root` rule here wins. Every window's VM shares the width; each installs it on load
-- and again from `refresh` when another window changed it.
local WIDTH_DEFAULT = 236
local WIDTH_STEP = 40
local WIDTH_MIN = 196
local WIDTH_MAX = 476
local width_applied: number? = nil

local function sidebar_width(): number?
	local w = tern.kv.get("sidebar_width")
	return if type(w) == "number" then math.clamp(math.floor(w), WIDTH_MIN, WIDTH_MAX) else nil
end

local function apply_width()
	local w = sidebar_width()
	if w == width_applied then
		return
	end
	width_applied = w
	tern.css("width", if w then ":root{--vt-w:" .. w .. "px}" else "")
end

-- One trail per window, including ordinary terminals and individual splits.
local trail: { number } = {}
local cursor = 0
local pane_session: { [number]: number } = {}

local function visit(pane: number?)
	if not pane or trail[cursor] == pane then
		return
	end
	for i = #trail, cursor + 1, -1 do
		trail[i] = nil
	end
	table.insert(trail, pane)
	if #trail > 200 then
		table.remove(trail, 1)
	end
	cursor = #trail
end

local function destination(step: number): number?
	for i = cursor + step, if step < 0 then 1 else #trail, step do
		if pane_session[trail[i]] and trail[i] ~= trail[cursor] then
			return i
		end
	end
	return nil
end

-- A reconnect can interrupt the agent list without affecting local panes.
local function sync_history(cx: WindowCx, snap: agents.Snapshot?)
	local back, forward = destination(-1), destination(1)
	local sessions: { [number]: number } = {}
	local tabs: { TabInfo } = if snap then snap.tabs else cx.session:tabs()
	for _, tab in tabs do
		sessions[tab.id] = tab.session
	end
	table.clear(pane_session)
	local panes: { [number]: PaneInfo } = if snap then snap.panes else cx.session:panes()
	for _, pane in panes do
		if type(pane.tab) == "number" then
			pane_session[pane.pane] = sessions[pane.tab]
		end
	end
	local before = trail[cursor]
	visit(if snap then snap.current else cx.session:focused())
	if before ~= trail[cursor] or back ~= destination(-1) or forward ~= destination(1) then
		tern.chrome.refresh()
	end
end

-- Move from the back so each move leaves earlier positions valid. A split tab
-- stays up if any of its agents still belongs in the main list.
local function order_later(cx: WindowCx, snap: agents.Snapshot)
	if snap.later == 0 then
		return
	end
	local later: { [number]: boolean } = {}
	for _, r in snap.rows do
		if r.tab then
			later[r.tab] = r.later and later[r.tab] ~= false
		end
	end
	local last: { [number]: number } = {}
	local deferred: { TabInfo } = {}
	for _, t in snap.tabs do
		last[t.session] = math.max(last[t.session] or 0, t.position)
		if later[t.id] then
			table.insert(deferred, t)
		end
	end
	table.sort(deferred, function(a: TabInfo, b: TabInfo) return a.position > b.position end)
	for _, t in deferred do
		local target = last[t.session]
		if t.position ~= target then
			cx.layout:order_tab(t.id, target)
		end
		last[t.session] = target - 1
	end
end

local function refresh(cx: WindowCx)
	local snap = agents.snapshot(cx)
	sync_history(cx, snap)
	if not snap then
		return
	end
	set_status(snap)
	if not MOBILE then
		set_widget(snap)
		order_later(cx, snap)
	end
	set_folders(snap)
	apply_width()
	if enabled() then
		paint(cx, snap, true)
	elseif next(painted()) ~= nil then
		-- Turned off: tabs that came into sight since (a host reconnected) lose our colors too.
		paint(cx, snap, false)
	end
end

local function safe_refresh(cx: WindowCx)
	local ok, err = pcall(function()
		refresh(cx)
	end)
	if not ok then
		tern.log.warn("refresh failed:", err)
	end
end

local function schedule()
	if scheduled then
		return
	end
	scheduled = true
	tern.timer(40, function(cx: WindowCx?)
		scheduled = false
		if cx then
			safe_refresh(cx)
		end
	end)
end

local function focus_pane(cx: WindowCx, pane: number, session: number?)
	if session and cx.sessions:current().id ~= session then
		cx.sessions:switch(session)
	end
	cx.layout:focus(pane)
	agents.note_focus(pane)
	schedule()
end

local function go(cx: WindowCx, row: agents.Row)
	focus_pane(cx, row.pane, row.session)
end

local function navigate(cx: WindowCx, step: number)
	sync_history(cx, nil)
	local index = destination(step)
	if index then
		local pane = trail[index]
		cursor = index
		focus_pane(cx, pane, pane_session[pane])
		tern.chrome.refresh()
	end
end

local function pick(cx: WindowCx, snap: agents.Snapshot)
	if #snap.rows == 0 then
		cx:toast("info", "열린 에이전트가 없어요")
		return
	end
	local items: { PickItem } = {}
	for _, r in agents.ordered(snap) do
		local where = if r.session then snap.sessions[r.session] else "숨긴 칸"
		table.insert(items, {
			label = r.title,
			detail = (if r.urgent then "우선 · " elseif r.later then "나중에 · " else "") .. WORD[r.state] .. " · " .. (where or ""),
			icon = if r.urgent then "flame" elseif r.later then "clock" else ICON[r.state],
			current = r.pane == snap.current,
			pane = format.id(r.pane),
		})
	end
	cx:pick({ items = items, placeholder = "에이전트로 이동", icon = "app-omp", action = "이동" })
		:next(function(item: PickItem?, err: string?, ncx: WindowCx?)
			if not ncx or err or not item then
				return
			end
			local pane = tonumber(item.pane)
			local now = agents.snapshot(ncx)
			for _, r in if now then now.rows else snap.rows do
				if r.pane == pane then
					go(ncx, r)
					return
				end
			end
			ncx:toast("info", "그 에이전트는 이미 닫혔어요")
		end)
end

-- The row of the focused agent, if the focused block is one.
local function current_row(snap: agents.Snapshot): agents.Row?
	for _, r in snap.rows do
		if r.pane == snap.current then
			return r
		end
	end
	return nil
end

tern.command({
	id = "attention",
	title = "에이전트: 다음 확인할 에이전트로",
	icon = "bell",
	keys = { "cmd+alt+shift+a" },
	run = function(cx)
		local snap = agents.snapshot(cx)
		if not snap then
			cx:toast("error", "에이전트 목록을 읽지 못했어요")
			return
		end
		local row = agents.next_attention(snap, snap.current)
		local here = current_row(snap)
		if row then
			go(cx, row)
		elseif here and agents.attention_rank(here.state) then
			cx:toast("info", "지금 보는 에이전트 말고는 확인할 에이전트가 없어요")
		else
			cx:toast("info", "확인할 에이전트가 없어요")
		end
	end,
})

-- One jump per state, for the status line's counts: each goes to the next agent in its state
-- after the focused one, so pressing it again walks through all of them.
local JUMPS: { { id: string, title: string, icon: string, none: string, want: (agents.Row) -> boolean } } = {
	{ id = "jump_urgent", title = "우선 확인할 에이전트로", icon = "flame", none = "우선 확인할",
		want = function(r) return r.urgent end },
	{ id = "jump_waiting", title = "답변 기다리는 에이전트로", icon = "help", none = "답변 기다리는",
		want = function(r) return r.state == "waiting" end },
	{ id = "jump_failed", title = "실패한 에이전트로", icon = "x-circle", none = "실패한",
		want = function(r) return r.state == "failed" end },
	{ id = "jump_done", title = "완료된 에이전트로", icon = "check", none = "완료된",
		want = function(r) return r.state == "done" end },
	{ id = "jump_working", title = "작업 중인 에이전트로", icon = "activity", none = "작업 중인",
		want = function(r) return r.state == "working" end },
	{ id = "jump_later", title = "나중에 확인할 에이전트로", icon = "clock", none = "나중에 확인할",
		want = function(r) return r.later end },
}

for _, j in JUMPS do
	tern.command({
		id = j.id,
		title = "에이전트: " .. j.title,
		icon = j.icon,
		run = function(cx)
			local snap = agents.snapshot(cx)
			if not snap then
				cx:toast("error", "에이전트 목록을 읽지 못했어요")
				return
			end
			local row = agents.next_where(snap, snap.current, j.want)
			local here = current_row(snap)
			if row then
				go(cx, row)
			elseif here and j.want(here) then
				cx:toast("info", "지금 보는 에이전트 말고는 " .. j.none .. " 에이전트가 없어요")
			else
				cx:toast("info", j.none .. " 에이전트가 없어요")
			end
		end,
	})
end

tern.command({
	id = "switch",
	title = "에이전트: 에이전트로 이동…",
	icon = "app-omp",
	keys = { "cmd+alt+shift+o" },
	run = function(cx)
		local snap = agents.snapshot(cx)
		if snap then
			pick(cx, snap)
		else
			cx:toast("error", "에이전트 목록을 읽지 못했어요")
		end
	end,
})

-- The later key can take ⌘L's place (Karabiner turning ⌘L into ⌘⌥⇧L while Tern is frontmost).
-- Outside an agent, ⌘L then still does what it does there: a browser block focuses its address
-- field, and a code view or SQLite block runs its own ⌘L actions, read from the keymap in effect.
local REMAPPED = "cmd+l"
local VIEW_PREFIX: { [string]: string } = {
	file = "editor.", database = "sqlite.", notebook = "notebook.", canvas = "canvas.", board = "board.", git = "git.",
}

local function pass_through(cx: WindowCx, info: PaneInfo?): boolean
	local kind = info and info.kind
	if kind == "browser" then
		cx:command("focus_address")
		return true
	end
	local prefix = if kind then VIEW_PREFIX[kind] else nil
	if not prefix then
		return false
	end
	local ran = false
	local names: { string } = cx.actions:keys()[REMAPPED] or {}
	for _, name in names do
		if string.sub(name, 1, #prefix) == prefix then
			ran = true
			local ok, err = pcall(function()
				cx:action(name)
			end)
			if not ok then
				tern.log.warn("⌘L action failed:", name, err)
			end
		end
	end
	return ran
end

local MARK_TOAST: { [agents.Mark]: { on: string, off: string } } = {
	later = { on = "나중에 확인으로 표시했어요", off = "나중에 표시를 지웠어요" },
	urgent = { on = "우선 확인으로 표시했어요", off = "우선 표시를 지웠어요" },
}

-- Marks the focused agent with `kind`, or unmarks it.
local function toggle_focused(cx: WindowCx, kind: agents.Mark)
	local snap = agents.snapshot(cx)
	local row = if snap then current_row(snap) else nil
	if not row then
		cx:toast("info", "에이전트 칸에서 실행해 주세요")
		return
	end
	if agents.toggle_mark(row.pane, kind) then
		cx:toast("success", MARK_TOAST[kind].on)
	else
		cx:toast("info", MARK_TOAST[kind].off)
	end
	schedule()
end

-- Tern binds ⌘U in SQLite blocks, which keeps a plugin off it; a `keybinds` entry in settings.json
-- puts it on ⌘U after that view's action (README).
tern.command({
	id = "urgent",
	title = "에이전트: 우선 확인 표시/해제",
	icon = "flame",
	keys = { "cmd+alt+shift+u" },
	run = function(cx)
		toggle_focused(cx, "urgent")
	end,
})

-- A remapped key can arrive several times for one press; presses this close together count once,
-- or a mark would toggle straight back.
local LATER_DEBOUNCE_MS = 400
local last_later = -math.huge

tern.command({
	id = "later",
	title = "에이전트: 나중에 확인 표시/해제",
	icon = "clock",
	keys = { "cmd+alt+shift+l" },
	run = function(cx)
		local now = tern.now()
		if now - last_later < LATER_DEBOUNCE_MS then
			return
		end
		last_later = now
		local focused = cx.session:focused()
		local info = if focused then cx.session:pane(focused) else nil
		if not (info and info.kind == "agent") and pass_through(cx, info) then
			return
		end
		toggle_focused(cx, "later")
	end,
})

tern.command({
	id = "toggle",
	title = "에이전트: 탭 상태 색 끄기/켜기",
	icon = "palette",
	available = function()
		return not MOBILE
	end,
	run = function(cx)
		if MOBILE then
			return
		end
		local on = tern.kv.get("enabled") == false
		tern.kv.set("enabled", on)
		if on then
			cx:toast("success", "탭 상태 색을 켰어요")
			schedule()
		else
			paint(cx, nil, false)
			cx:toast("info", "탭 상태 색을 껐어요")
		end
	end,
})

local function set_width(cx: WindowCx, w: number?)
	tern.kv.set("sidebar_width", if w and w ~= WIDTH_DEFAULT then w else nil)
	apply_width()
	cx:toast("info", "사이드바 너비 " .. (sidebar_width() or WIDTH_DEFAULT) .. "px")
end

local WIDTHS: { { id: string, title: string, icon: string, by: number? } } = {
	{ id = "sidebar_wider", title = "사이드바: 넓히기", icon = "sidebar", by = WIDTH_STEP },
	{ id = "sidebar_narrower", title = "사이드바: 좁히기", icon = "sidebar", by = -WIDTH_STEP },
	{ id = "sidebar_reset", title = "사이드바: 기본 너비로", icon = "redo", by = nil },
}

for _, c in WIDTHS do
	tern.command({
		id = c.id,
		title = c.title,
		icon = c.icon,
		available = function()
			return not MOBILE
		end,
		run = function(cx)
			if MOBILE then
				return
			end
			local by = c.by
			set_width(cx, if by then math.clamp((sidebar_width() or WIDTH_DEFAULT) + by, WIDTH_MIN, WIDTH_MAX) else nil)
		end,
	})
end

tern.chrome.status(function(_pane: StatusPaneInfo): { StatusSegment }?
	return status_segments
end)

if not MOBILE then
	apply_width()

	for _, nav in {
		{ id = "prev", icon = "arrow-left", title = "포커스 기록: 이전 칸으로", step = -1 },
		{ id = "next", icon = "arrow-right", title = "포커스 기록: 다음 칸으로", step = 1 },
	} do
		tern.command({
			id = nav.id,
			title = nav.title,
			run = function(cx)
				navigate(cx, nav.step)
			end,
		})
		tern.chrome.widget(nav.id, {
			name = nav.title,
			icon = nav.icon,
			description = nav.title,
			render = function(_pane: StatusPaneInfo?): WidgetView?
				local available = destination(nav.step) ~= nil
				return {
					text = "",
					title = nav.title,
					tone = if available then "accent" else "muted",
					command = if available then "plugin.agent-tabs." .. nav.id else nil,
				}
			end,
		})
	end

	tern.chrome.widget("agents", {
		name = "에이전트",
		description = "확인할 에이전트 수. 카드에서 에이전트로 가거나 우선·나중에로 표시합니다.",
		icon = "app-omp",
		render = function(_pane: StatusPaneInfo?): WidgetView?
			return widget_view
		end,
	})

	-- A button on the widget card: its row is the agent's pane id.
	tern.on("widget_action", function(ev: WidgetActionEvent, cx: WindowCx): boolean?
		if ev.widget ~= "agents" then
			return nil
		end
		local snap = agents.snapshot(cx)
		if not snap then
			cx:toast("error", "에이전트 목록을 읽지 못했어요")
			return true
		end
		local pane = tonumber(ev.row)
		local row: agents.Row? = nil
		for _, r in snap.rows do
			if r.pane == pane then
				row = r
				break
			end
		end
		if not row then
			cx:toast("info", "그 에이전트는 이미 닫혔어요")
		elseif ev.act == "go" then
			go(cx, row)
		elseif ev.act == "urgent" or ev.act == "later" then
			local kind: agents.Mark = if ev.act == "urgent" then "urgent" else "later"
			agents.toggle_mark(row.pane, kind)
			schedule()
		end
		return true
	end)

	-- Before a reload replaces the plugin, or when it is turned off or removed: the tabs lose the
	-- colors this VM gave them, so a removed plugin leaves none behind; after a reload the new VM
	-- paints them again.
	tern.on("unload", function(cx: WindowCx?)
		if cx then
			paint(cx, nil, false)
		end
	end)

	tern.on("agent_state", function(ev: AgentStateEvent, cx: WindowCx)
		agents.note_state(ev.pane, ev.old, ev.new, cx.session:focused())
		schedule()
	end)

	tern.on("agent_finished", function(ev: AgentFinishedEvent, cx: WindowCx)
		agents.note_finished(ev.pane, ev.result, cx.session:focused())
		schedule()
	end)

	-- This window closed them: their entries go now, even while a host is away.
	tern.on("pane_closed", function(ev: PaneEvent, _cx: WindowCx)
		agents.forget(ev.pane)
		schedule()
	end)

	tern.on("tab_closed", function(ev: TabEvent, _cx: WindowCx)
		local id = format.id(ev.tab)
		known_tabs[id] = nil
		if painted()[id] ~= nil then
			save_painted({ [id] = false })
		end
		schedule()
	end)

	tern.on("focus", function(ev: FocusEvent, cx: WindowCx)
		if ev.pane == cx.session:focused() then
			visit(ev.pane)
			tern.chrome.refresh()
		end
		schedule()
	end)

	-- Tern inserts after the active tab. Append once, then let the normal
	-- refresh keep the session's later tabs below the new one.
	tern.on("tab_created", function(ev: TabEvent, cx: WindowCx)
		schedule()
		local created: TabInfo? = nil
		local last: { [number]: number } = {}
		for _, t in cx.session:tabs() do
			last[t.session] = math.max(last[t.session] or 0, t.position)
			if t.id == ev.tab then
				created = t
			end
		end
		if created and created.position < last[created.session] then
			cx.layout:order_tab(created.id, last[created.session])
		end
	end)

	for _, name in { "pane_created", "title", "session_ended" } do
		tern.on(name, function(_ev: any, _cx: WindowCx)
			schedule()
		end)
	end

	tern.on("window_start", function(cx: WindowCx)
		visit(cx.session:focused())
		schedule()
	end)

	local function poll(cx: WindowCx?)
		tern.timer(POLL_MS, poll)
		if cx then
			safe_refresh(cx)
		end
	end
	tern.timer(200, poll)
end
