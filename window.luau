--!strict
-- Agent tab status for Tern: every agent's state on its tab in Tern's own tab list, across all
-- sessions and hosts, plus jumps to the agents that need you.
-- Tab colors are session state, so every window and the phone show them; only a desktop window
-- paints them.

local format = require("./format")
local agents = require("./agents")

local MOBILE = tern.runtime.os == "ios" or tern.runtime.os == "android"
local POLL_MS = 1000

-- A tab takes the color of its most urgent agent needing you, then purple for one marked to look at
-- later. Working agents leave it uncolored: Tern's own tab icon already shows work, and a color
-- only for what needs you stands out more.
local COLOR: { [agents.State]: TabColor } = { waiting = "orange", failed = "red", done = "green" }
local RANK: { [agents.State]: number } = { waiting = 1, failed = 2, done = 3 }
local LATER_COLOR: TabColor = "purple"
local LATER_RANK = 4

local scheduled = false
local status_segments: { StatusSegment }? = nil
local status_key = ""

local function enabled(): boolean
	return not MOBILE and tern.kv.get("enabled") ~= false
end

local function set_status(snap: agents.Snapshot)
	local key = snap.waiting .. ":" .. snap.failed .. ":" .. snap.done .. ":" .. snap.working .. ":" .. snap.later
	if key == status_key then
		return
	end
	status_key = key
	local segs: { StatusSegment } = {}
	if snap.waiting > 0 then
		table.insert(segs, { text = "답변 " .. snap.waiting, icon = "help", tone = "warn", command = "plugin.agent-tabs.attention" })
	end
	if snap.failed > 0 then
		table.insert(segs, { text = "실패 " .. snap.failed, icon = "x-circle", tone = "error", command = "plugin.agent-tabs.attention" })
	end
	if snap.done > 0 then
		table.insert(segs, { text = "완료 " .. snap.done, icon = "check", tone = "ok", command = "plugin.agent-tabs.attention" })
	end
	if snap.working > 0 then
		table.insert(segs, { text = "작업 " .. snap.working, icon = "activity", tone = "accent", command = "plugin.agent-tabs.switch" })
	end
	if snap.later > 0 then
		table.insert(segs, { text = "나중에 " .. snap.later, icon = "clock", tone = "muted", command = "plugin.agent-tabs.switch" })
	end
	status_segments = if #segs > 0 then segs else nil
	tern.chrome.refresh()
end

-- Colors this plugin set, by tab id. A tab whose color is not one of these is the user's and is
-- left alone.
local function painted(): { [string]: TabColor }
	local p = tern.kv.get("painted")
	return if type(p) == "table" then p :: any else {}
end

local function clean(value: any): any
	return if value == tern.json.null then nil else value
end

-- Gives every tab this window sees its most urgent agent's color (none when `snap` is nil). While
-- a remote host is not connected its tabs are out of sight and keep their entries, so their colors
-- are still known as ours when they come back; once every host is connected, an unseen tab is a
-- closed one and its entry goes. Writes the map only when it changed.
local function paint(cx: WindowCx, snap: agents.Snapshot?)
	local want: { [number]: TabColor } = {}
	if snap then
		local best: { [number]: number } = {}
		for _, r in snap.rows do
			local rank = RANK[r.state] or (if r.later then LATER_RANK else nil)
			if rank and rank < (best[r.tab] or math.huge) then
				best[r.tab] = rank
				want[r.tab] = COLOR[r.state] or LATER_COLOR
			end
		end
	end
	local mine = painted()
	local seen: { [string]: boolean } = {}
	local changed = false
	for _, t in cx.session:tabs() do
		local id = format.id(t.id)
		seen[id] = true
		local cur: TabColor? = clean(t.color)
		local ours = mine[id]
		local w: TabColor? = if cur == nil or cur == ours then want[t.id] else nil
		if (cur == nil or cur == ours) and cur ~= w then
			cx.layout:color_tab(t.id, w)
		end
		if ours ~= w then
			mine[id] = w
			changed = true
		end
	end
	if snap and snap.complete then
		for id in mine do
			if not seen[id] then
				mine[id] = nil
				changed = true
			end
		end
	end
	if changed then
		tern.kv.set("painted", mine)
	end
end

local function refresh(cx: WindowCx)
	if MOBILE then
		return
	end
	local snap = agents.snapshot(cx)
	if not snap then
		return
	end
	set_status(snap)
	if enabled() then
		paint(cx, snap)
	end
end

local function safe_refresh(cx: WindowCx)
	local ok, err = pcall(refresh, cx)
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

local function go(cx: WindowCx, row: agents.Row)
	if cx.sessions:current().id ~= row.session then
		cx.sessions:switch(row.session)
	end
	cx.layout:focus(row.pane)
	agents.note_focus(row.pane)
	schedule()
end

local WORD: { [agents.State]: string } = {
	waiting = "답변 필요", failed = "실패", done = "완료", working = "작업 중", idle = "대기", exited = "종료됨",
}
local ICON: { [agents.State]: string } = {
	waiting = "help", failed = "x-circle", done = "check", working = "activity", idle = "app-omp", exited = "stop",
}

local function pick(cx: WindowCx, snap: agents.Snapshot)
	if #snap.rows == 0 then
		cx:toast("info", "열린 에이전트가 없어요")
		return
	end
	-- Marked for later first, then those needing you, then the rest in Tern's order.
	local pos: { [agents.Row]: number } = {}
	for i, r in snap.rows do
		pos[r] = i
	end
	local function rank(r: agents.Row): number
		return if r.later then 0 else agents.attention_rank(r.state) or 9
	end
	local ordered = table.clone(snap.rows)
	table.sort(ordered, function(a, b)
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		return pos[a] < pos[b]
	end)
	local items: { PickItem } = {}
	for _, r in ordered do
		table.insert(items, {
			label = r.title,
			detail = (if r.later then "나중에 · " else "") .. WORD[r.state] .. " · " .. (snap.sessions[r.session] or ""),
			icon = if r.later then "clock" else ICON[r.state],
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

tern.command({
	id = "attention",
	title = "에이전트: 다음 확인할 에이전트로",
	icon = "bell",
	keys = { "cmd+alt+shift+a" },
	run = function(cx)
		local snap = agents.snapshot(cx)
		local row = if snap then agents.next_attention(snap, snap.current) else nil
		if row then
			go(cx, row)
		else
			cx:toast("info", "확인할 에이전트가 없어요")
		end
	end,
})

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

tern.command({
	id = "later",
	title = "에이전트: 나중에 확인 표시/해제",
	icon = "clock",
	keys = { "cmd+alt+shift+l" },
	run = function(cx)
		local focused = cx.session:focused()
		local snap = agents.snapshot(cx)
		local row: agents.Row? = nil
		for _, r in if snap then snap.rows else {} do
			if r.pane == focused then
				row = r
			end
		end
		if not row then
			cx:toast("info", "에이전트 칸에서 실행해 주세요")
			return
		end
		if agents.toggle_later(row.pane) then
			cx:toast("success", "나중에 확인으로 표시했어요")
		else
			cx:toast("info", "나중에 표시를 지웠어요")
		end
		schedule()
	end,
})

tern.command({
	id = "toggle",
	title = "에이전트: 탭 상태 색 끄기/켜기",
	icon = "palette",
	run = function(cx)
		if MOBILE then
			return
		end
		local on = tern.kv.get("enabled") == false
		tern.kv.set("enabled", on)
		if on then
			schedule()
		else
			paint(cx, nil)
		end
	end,
})

tern.chrome.status(function(_pane: StatusPaneInfo): { StatusSegment }?
	return status_segments
end)

tern.on("agent_state", function(ev: AgentStateEvent, cx: WindowCx)
	agents.note_state(ev.pane, ev.old, ev.new, cx.session:focused())
	schedule()
end)

tern.on("agent_finished", function(ev: AgentFinishedEvent, cx: WindowCx)
	agents.note_finished(ev.pane, ev.result, cx.session:focused())
	schedule()
end)

for _, name in { "focus", "tab_created", "tab_closed", "pane_created", "pane_closed", "title", "session_ended" } do
	tern.on(name, function(_ev: any, _cx: WindowCx)
		schedule()
	end)
end

tern.on("window_start", function(_cx: WindowCx)
	schedule()
end)

local function poll(cx: WindowCx?)
	tern.timer(POLL_MS, poll)
	if cx then
		safe_refresh(cx)
	end
end
tern.timer(200, poll)
