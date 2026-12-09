--!strict
-- Every agent across all sessions and hosts, with a derived state that remembers finished turns
-- nobody has looked at yet.

local format = require("./format")

local agents = {}

export type State = "waiting" | "failed" | "done" | "working" | "idle" | "exited"

export type Row = {
	pane: number,
	-- Nil for a parked agent (in its session's deck, still running): it has no tab to color.
	tab: number?,
	session: number?,
	title: string,
	state: State,
	-- Marked by the user to look at later; stays until they unmark it or the agent closes.
	later: boolean,
	-- Marked by the user to look at first; stays until they unmark it or the agent closes. An agent
	-- holds at most one of the two marks.
	urgent: boolean,
}

export type Snapshot = {
	rows: { Row },
	-- Session id -> "name" or "name · host" for sessions on a remote host.
	sessions: { [number]: string },
	-- This window's tabs, as `cx.session:tabs()` gave them.
	tabs: { TabInfo },
	-- This window's panes by id, as `cx.session:panes()` gave them, parked ones included.
	panes: { [number]: PaneInfo },
	-- Every attached host is connected, so this window sees every tab there is.
	complete: boolean,
	waiting: number,
	working: number,
	done: number,
	failed: number,
	later: number,
	urgent: number,
	current: number?,
}

-- Turns that ended while their pane was not focused, until the pane is focused, by pane id. Kept
-- in kv, which every window's VM shares: a turn read in one window is read in all of them, or the
-- other windows would paint its tab again.
local function unread_map(): { [string]: "done" | "failed" }
	local m = tern.kv.get("unread")
	return if type(m) == "table" then m :: any else {}
end

local function set_unread(pane: number, state: ("done" | "failed")?)
	local m = unread_map()
	local id = format.id(pane)
	if m[id] ~= state then
		m[id] = state :: any
		tern.kv.set("unread", m)
	end
end

local function is_unread(pane: number): boolean
	return unread_map()[format.id(pane)] ~= nil
end

-- The pane each window focuses, by window key, so a turn that ends on a pane another window shows
-- is read there, not unread here. A window rewrites its entry when its focus moves and at least
-- every HEARTBEAT_S; an entry older than STALE_S is a closed window's. A window behind others
-- still counts: its focused pane is the one it shows when brought forward.
local HEARTBEAT_S = 10
local STALE_S = 30
type FocusEntry = { pane: string?, at: number }

local function focus_map(): { [string]: FocusEntry }
	local m = tern.kv.get("focus")
	return if type(m) == "table" then m :: any else {}
end

local function note_window_focus(window: string, pane: number?)
	local m = focus_map()
	local key = "w" .. window
	local id = if pane then format.id(pane) else nil
	local now = os.time()
	local e = m[key]
	if e and e.pane == id and now - e.at < HEARTBEAT_S then
		return
	end
	m[key] = { pane = id, at = now }
	for k, v in m do
		if now - v.at >= STALE_S then
			m[k] = nil
		end
	end
	tern.kv.set("focus", m)
end

-- Whether `pane` is focused here (`focused`) or in another open window.
local function in_view(pane: number, focused: number?): boolean
	if pane == focused then
		return true
	end
	local id = format.id(pane)
	local now = os.time()
	for _, e in focus_map() do
		if e.pane == id and now - e.at < STALE_S then
			return true
		end
	end
	return false
end

-- Agent panes this VM has seen. Another window sees other tabs, so a pane missing here is closed
-- only if this VM saw it before; pruning everything unseen would wipe the other windows' entries.
local known: { [number]: boolean } = {}
-- Each agent's raw state at the previous look, to catch turns that ended between events.
local raw_prev: { [number]: string } = {}
-- When each working agent started its current stretch of work, and how long its last one ran and
-- when it ended. One end arrives up to three times (agent_state, agent_finished, the poll) within
-- END_WINDOW_MS, and all of them read the same length.
local working_since: { [number]: number } = {}
local last_work: { [number]: { ms: number, ended: number } } = {}
local END_WINDOW_MS = 2500
-- Work shorter than this is a blip (omp titling a session after a turn), not a turn to report.
local MIN_TURN_MS = 2000
-- Until the first snapshot, this VM has watched no work start, so an end with no start seen is a
-- turn (the plugin loaded mid-turn). After it, the poll sees any work that runs for a second, so
-- an end with no start seen was too short to be a turn.
local primed = false

local ATTENTION: { [State]: number } = { waiting = 1, failed = 2, done = 3 }

function agents.attention_rank(state: State): number?
	return ATTENTION[state]
end

-- The marks the user puts on agents, by pane id: "later" to look at later, "urgent" to look at
-- first. Each kind is its own kv entry, so a reload or restart keeps them.
export type Mark = "later" | "urgent"
local MARKS: { Mark } = { "later" :: Mark, "urgent" :: Mark }

local function marks_of(kind: Mark): { [string]: boolean }
	local m = tern.kv.get(kind)
	return if type(m) == "table" then m :: any else {}
end

-- Marks `pane` with `kind`, or unmarks it; returns whether it is marked now. Marking takes the
-- other mark off: an agent is not both to look at first and to look at later.
function agents.toggle_mark(pane: number, kind: Mark): boolean
	local id = format.id(pane)
	local marks = marks_of(kind)
	local on = not marks[id]
	marks[id] = if on then true else nil :: any
	tern.kv.set(kind, marks)
	if on then
		for _, other: Mark in MARKS do
			local om = marks_of(other)
			if other ~= kind and om[id] then
				om[id] = nil
				tern.kv.set(other, om)
			end
		end
	end
	return on
end

function agents.note_focus(pane: number)
	set_unread(pane, nil)
end

-- `pane` closed: its unread turn, its mark and its timing go.
function agents.forget(pane: number)
	local id = format.id(pane)
	local unread = unread_map()
	if unread[id] then
		unread[id] = nil
		tern.kv.set("unread", unread)
	end
	for _, kind: Mark in MARKS do
		local marks = marks_of(kind)
		if marks[id] then
			marks[id] = nil
			tern.kv.set(kind, marks)
		end
	end
	known[pane] = nil
	raw_prev[pane] = nil
	working_since[pane] = nil
	last_work[pane] = nil
end

local function started(pane: number, now: number)
	if working_since[pane] == nil then
		working_since[pane] = now
		last_work[pane] = nil
	end
end

local function stopped(pane: number, now: number)
	local since = working_since[pane]
	if since then
		last_work[pane] = { ms = now - since, ended = now }
		working_since[pane] = nil
	end
end

-- Whether the work that ended (or is ending) on `pane` ran long enough to be a turn.
local function was_turn(pane: number, now: number): boolean
	local since = working_since[pane]
	if since then
		return now - since >= MIN_TURN_MS
	end
	local last = last_work[pane]
	if last and now - last.ended < END_WINDOW_MS then
		return last.ms >= MIN_TURN_MS
	end
	return not primed
end

function agents.note_finished(pane: number, result: string, focused: number?)
	if result == "closed" then
		agents.forget(pane)
		return
	end
	local now = tern.now()
	local turn = was_turn(pane, now)
	stopped(pane, now)
	if in_view(pane, focused) then
		return
	end
	if result == "failed" then
		set_unread(pane, "failed")
	elseif result == "done" and turn then
		set_unread(pane, "done")
	end
end

-- An agent that went from working to idle finished a turn, even when no finish event arrived.
-- A finished turn stays unread until its pane is focused: a new turn does not clear it.
function agents.note_state(pane: number, old: string?, new: string, focused: number?)
	raw_prev[pane] = new
	local now = tern.now()
	if new == "working" then
		started(pane, now)
		return
	end
	local turn = was_turn(pane, now)
	stopped(pane, now)
	if old == "working" and new == "idle" and turn and not is_unread(pane) and not in_view(pane, focused) then
		set_unread(pane, "done")
	end
end

local function derive(raw: string, unread: { [string]: "done" | "failed" }, pane: number): State
	if raw == "waiting_input" then
		return "waiting"
	elseif raw == "working" then
		return "working"
	elseif raw == "exited" then
		return "exited"
	end
	return unread[format.id(pane)] or "idle"
end

-- Nil when the agent list can't be read (a host mid-reconnect): callers keep what they showed,
-- rather than reading "no agents" and clearing every mark.
function agents.snapshot(cx: WindowCx): Snapshot?
	local ok, list = pcall(function()
		return cx.agents:list()
	end)
	if not ok or not list then
		return nil
	end
	local focused = cx.session:focused()
	note_window_focus(cx:window_key(), focused)
	if focused then
		set_unread(focused, nil)
	end

	local panes: { [number]: PaneInfo } = {}
	for _, p in cx.session:panes() do
		panes[p.pane] = p
	end
	local tabs = cx.session:tabs()
	local session_of: { [number]: number } = {}
	for _, t in tabs do
		session_of[t.id] = t.session
	end
	local hosts: { [number]: string } = {}
	local okh, hl = pcall(function()
		return cx.hosts:list()
	end)
	local complete = okh and hl ~= nil
	if okh and hl then
		for _, h in hl do
			if h.kind == "remote" then
				hosts[h.id] = h.name
				complete = complete and h.state == "connected"
			end
		end
	end
	local snap: Snapshot = {
		rows = {}, sessions = {}, tabs = tabs, panes = panes, complete = complete,
		waiting = 0, working = 0, done = 0, failed = 0, later = 0, urgent = 0, current = focused,
	}
	for _, s in cx.sessions:list() do
		local host = hosts[s.host]
		snap.sessions[s.id] = if host then s.name .. " · " .. host else s.name
	end

	-- Every listed agent is alive, parked ones included. Raw states go first: a transition can
	-- mark a turn unread, which the rows below read.
	local alive: { [number]: boolean } = {}
	for _, a in list do
		alive[a.pane] = true
		if panes[a.pane] and raw_prev[a.pane] ~= a.state then
			agents.note_state(a.pane, raw_prev[a.pane], a.state, focused)
		end
	end

	local unread = unread_map()
	local later, urgent = marks_of("later"), marks_of("urgent")
	for _, a in list do
		local info = panes[a.pane]
		if info then
			local tab = info.tab
			local state: State = derive(a.state, unread, a.pane)
			local id = format.id(a.pane)
			local is_urgent = urgent[id] == true
			local is_later = not is_urgent and later[id] == true
			local row: Row = {
				pane = a.pane,
				tab = tab,
				session = if tab then session_of[tab] else nil,
				title = if info.title ~= "" then info.title else "agent",
				state = state,
				later = is_later,
				urgent = is_urgent,
			}
			table.insert(snap.rows, row)
			if is_urgent then
				snap.urgent += 1
			elseif is_later then
				snap.later += 1
			end
			if state == "waiting" then
				snap.waiting += 1
			elseif state == "working" then
				snap.working += 1
			elseif state == "done" then
				snap.done += 1
			elseif state == "failed" then
				snap.failed += 1
			end
		end
	end
	for pane in raw_prev do
		if not alive[pane] then
			raw_prev[pane] = nil
			working_since[pane] = nil
			last_work[pane] = nil
		end
	end
	-- Kv entries outlive a host's reconnect; once every host is connected, an agent this VM saw
	-- and no longer sees has closed.
	if complete then
		local gone: { [string]: boolean } = {}
		for pane in known do
			if not alive[pane] then
				gone[format.id(pane)] = true
				known[pane] = nil
			end
		end
		if next(gone) then
			local pruned_unread = false
			for id in gone do
				if unread[id] then
					unread[id] = nil
					pruned_unread = true
				end
			end
			if pruned_unread then
				tern.kv.set("unread", unread)
			end
			local by_kind: { [Mark]: { [string]: boolean } } = { later = later, urgent = urgent }
			for kind, marks in by_kind do
				local pruned = false
				for id in gone do
					if marks[id] then
						marks[id] = nil
						pruned = true
					end
				end
				if pruned then
					tern.kv.set(kind, marks)
				end
			end
		end
	end
	for pane in alive do
		known[pane] = true
	end
	primed = true
	return snap
end

-- The next row after `from` in Tern's order, wrapping around, among those `rank` ranks: the lowest
-- rank wins, ties go to the nearest after `from`, and `from` itself is never the answer.
local function next_after(snap: Snapshot, from: number?, rank: (Row) -> number?): Row?
	local n = #snap.rows
	local start = 0
	for i, r in snap.rows do
		if r.pane == from then
			start = i
			break
		end
	end
	local best: Row? = nil
	local best_rank = math.huge
	for step = 1, n do
		local r = snap.rows[(start + step - 1) % n + 1]
		local k = rank(r)
		if k and r.pane ~= from and k < best_rank then
			best, best_rank = r, k
		end
	end
	return best
end

-- The next agent needing the user after `from`: those marked to look at first before the rest,
-- and in each group waiting first, then failed, then finished.
function agents.next_attention(snap: Snapshot, from: number?): Row?
	return next_after(snap, from, function(r: Row): number?
		local k = ATTENTION[r.state]
		return if k and not r.urgent then k + 3 else k
	end)
end

-- The rows in the order the picker and the widget card list them: marked to look at first, then
-- those needing you (waiting, failed, finished), then marked for later, then the rest, each group
-- in Tern's order.
function agents.ordered(snap: Snapshot): { Row }
	local pos: { [Row]: number } = {}
	for i, r in snap.rows do
		pos[r] = i
	end
	local function rank(r: Row): number
		local k = ATTENTION[r.state]
		if r.urgent then
			return (k or 4) / 10
		end
		return k or (if r.later then 4 else 9)
	end
	local out = table.clone(snap.rows)
	table.sort(out, function(a: Row, b: Row): boolean
		local ra, rb = rank(a), rank(b)
		if ra ~= rb then
			return ra < rb
		end
		return pos[a] < pos[b]
	end)
	return out
end

-- The next agent after `from` that `want` picks.
function agents.next_where(snap: Snapshot, from: number?, want: (Row) -> boolean): Row?
	return next_after(snap, from, function(r: Row): number?
		return if want(r) then 1 else nil
	end)
end

return agents
