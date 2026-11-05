--!strict
-- Every agent across all sessions and hosts, with a derived state that remembers finished turns
-- nobody has looked at yet.

local format = require("./format")

local agents = {}

export type State = "waiting" | "failed" | "done" | "working" | "idle" | "exited"

export type Row = {
	pane: number,
	tab: number,
	session: number,
	title: string,
	state: State,
	-- Marked by the user to look at later; stays until they unmark it or the agent closes.
	later: boolean,
}

export type Snapshot = {
	rows: { Row },
	-- Session id -> "name" or "name · host" for sessions on a remote host.
	sessions: { [number]: string },
	-- Every attached host is connected, so this window sees every tab there is.
	complete: boolean,
	waiting: number,
	working: number,
	done: number,
	failed: number,
	later: number,
	current: number?,
}

-- Turns that ended while their pane was not focused, until the pane is focused.
local unread: { [number]: "done" | "failed" } = {}
-- Each agent's raw state at the previous snapshot, to catch turns that ended between events.
local raw_prev: { [number]: string } = {}
-- When each working agent started its current stretch of work, and how long its last one ran.
-- One end arrives up to three times (agent_state, agent_finished, the poll); all read the same length.
local working_since: { [number]: number } = {}
local last_work_ms: { [number]: number } = {}
-- Work shorter than this is a blip (omp titling a session after a turn), not a turn to report.
local MIN_TURN_MS = 2000

local ATTENTION: { [State]: number } = { waiting = 1, failed = 2, done = 3 }

function agents.attention_rank(state: State): number?
	return ATTENTION[state]
end

-- Agents marked to look at later, by pane id; kept in kv so a reload or restart keeps them.
local function later_marks(): { [string]: boolean }
	local m = tern.kv.get("later")
	return if type(m) == "table" then m :: any else {}
end

-- Marks `pane` to look at later, or unmarks it; returns whether it is marked now.
function agents.toggle_later(pane: number): boolean
	local marks = later_marks()
	local id = format.id(pane)
	local on = not marks[id]
	marks[id] = if on then true else nil
	tern.kv.set("later", marks)
	return on
end

function agents.note_focus(pane: number)
	unread[pane] = nil
end

local function started(pane: number, now: number)
	if working_since[pane] == nil then
		working_since[pane] = now
		last_work_ms[pane] = nil
	end
end

local function stopped(pane: number, now: number)
	local since = working_since[pane]
	if since then
		last_work_ms[pane] = now - since
		working_since[pane] = nil
	end
end

-- Whether the work that ended (or is ending) on `pane` ran long enough to be a turn. Work whose
-- start was never seen (the plugin loaded mid-turn) counts as a turn.
local function was_turn(pane: number, now: number): boolean
	local since = working_since[pane]
	local ms = if since then now - since else last_work_ms[pane]
	return ms == nil or ms >= MIN_TURN_MS
end

function agents.note_finished(pane: number, result: string, focused: number?)
	local now = tern.now()
	local turn = was_turn(pane, now)
	stopped(pane, now)
	if pane == focused then
		return
	end
	if result == "failed" then
		unread[pane] = "failed"
	elseif result == "done" and turn then
		unread[pane] = "done"
	end
end

-- An agent that went from working to idle finished a turn, even when no finish event arrived.
-- A finished turn stays unread until its pane is focused: a new turn does not clear it.
function agents.note_state(pane: number, old: string?, new: string, focused: number?)
	local now = tern.now()
	if new == "working" then
		started(pane, now)
		return
	end
	stopped(pane, now)
	if old == "working" and new == "idle" and was_turn(pane, now) and pane ~= focused and unread[pane] == nil then
		unread[pane] = "done"
	end
end

local function derive(raw: string, pane: number): State
	if raw == "waiting_input" then
		return "waiting"
	elseif raw == "working" then
		return "working"
	elseif raw == "exited" then
		return "exited"
	end
	return unread[pane] or "idle"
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
	if focused then
		unread[focused] = nil
	end

	local panes: { [number]: PaneInfo } = {}
	for _, p in cx.session:panes() do
		panes[p.pane] = p
	end
	local session_of: { [number]: number } = {}
	for _, t in cx.session:tabs() do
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
		rows = {}, sessions = {}, complete = complete,
		waiting = 0, working = 0, done = 0, failed = 0, later = 0, current = focused,
	}
	for _, s in cx.sessions:list() do
		local host = hosts[(s :: any).host]
		snap.sessions[s.id] = if host then s.name .. " · " .. host else s.name
	end

	local marks = later_marks()
	local alive: { [number]: boolean } = {}
	for _, a in list do
		local info = panes[a.pane]
		local tab = info and info.tab
		local session = if tab then session_of[tab] else nil
		if info and tab and session then
			alive[a.pane] = true
			if raw_prev[a.pane] ~= a.state then
				agents.note_state(a.pane, raw_prev[a.pane], a.state, focused)
			end
			raw_prev[a.pane] = a.state
			local state = derive(a.state, a.pane)
			local is_later = marks[format.id(a.pane)] == true
			table.insert(snap.rows, {
				pane = a.pane,
				tab = tab,
				session = session,
				title = info.title or "agent",
				state = state,
				later = is_later,
			})
			if is_later then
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
			last_work_ms[pane] = nil
		end
	end
	for pane in unread do
		if not alive[pane] then
			unread[pane] = nil
		end
	end
	-- A mark outlives a host's reconnect; once every host is connected, an unseen agent has closed.
	if complete then
		local pruned = false
		for id in marks do
			if not alive[tonumber(id) :: number] then
				marks[id] = nil
				pruned = true
			end
		end
		if pruned then
			tern.kv.set("later", marks)
		end
	end
	return snap
end

-- The next agent needing the user after `from` (waiting first, then failed, then finished).
function agents.next_attention(snap: Snapshot, from: number?): Row?
	local best: Row? = nil
	local best_rank = math.huge
	for _, r in snap.rows do
		local rank = ATTENTION[r.state]
		if rank and r.pane ~= from and rank < best_rank then
			best, best_rank = r, rank
		end
	end
	return best
end

return agents
