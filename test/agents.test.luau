-- Run: luau test/agents.test.luau -a "$(cat format.luau)" "$(cat agents.luau)"
-- The agent model against a stand-in `tern` (kv in memory, a clock the test moves). The module
-- keeps state between calls, so the cases run in order and use distinct pane ids.

local store: { [string]: any } = {}
local clock = 0
local tern = {
	kv = {
		get = function(k: string): any
			return store[k]
		end,
		set = function(k: string, v: any)
			store[k] = v
		end,
	},
	now = function(): number
		return clock
	end,
	json = { null = {} },
}

-- `luau` keeps its global table read-only, so the modules load with `tern` in an environment of
-- their own: the runner passes their sources (`luau test/agents.test.luau -a "$(cat format.luau)"
-- "$(cat agents.luau)"`).
local format_src, agents_src = ...
local function load(name: string, src: string, modules: { [string]: any }): any
	local chunk = assert(loadstring(src, name))
	setfenv(chunk, setmetatable({
		tern = tern,
		require = function(path: string): any
			return assert(modules[path], path)
		end,
	}, { __index = getfenv() }))
	return chunk()
end
local format = load("format", format_src, {})
local agents = load("agents", agents_src, { ["./format"] = format })

local failed = 0
local function eq(name: string, got: any, want: any)
	if got ~= want then
		failed += 1
		print(`FAIL {name}: got {tostring(got)}, want {tostring(want)}`)
	end
end

local function unread(pane: number): string?
	return (store.unread or {})[tostring(pane)]
end

-- Marks: an agent holds one of the two at most.
eq("mark urgent", agents.toggle_mark(1, "urgent"), true)
eq("mark later", agents.toggle_mark(1, "later"), true)
eq("later took urgent off", store.urgent["1"], nil)
eq("unmark later", agents.toggle_mark(1, "later"), false)
eq("later gone", store.later["1"], nil)

-- Before the first snapshot an end with no start seen is a turn: the plugin loaded mid-turn.
agents.note_finished(2, "done", nil)
eq("end seen first counts before priming", unread(2), "done")

-- A turn of 3 seconds out of sight is unread.
clock = 10000
agents.note_state(3, nil, "working", nil)
clock = 13000
agents.note_state(3, "working", "idle", nil)
eq("long turn unread", unread(3), "done")
agents.note_focus(3)
eq("focus reads it", unread(3), nil)

-- Work under 2 seconds (omp titling a session) is no turn.
clock = 20000
agents.note_state(4, nil, "working", nil)
clock = 21000
agents.note_state(4, "working", "idle", nil)
agents.note_finished(4, "done", nil)
eq("blip not unread", unread(4), nil)

-- A turn that ends on the focused pane is read already.
clock = 30000
agents.note_state(5, nil, "working", 5)
clock = 35000
agents.note_state(5, "working", "idle", 5)
eq("focused turn read", unread(5), nil)

-- A failure counts even when short; closing forgets the pane's marks and unread turn.
clock = 40000
agents.note_state(6, nil, "working", nil)
clock = 40500
agents.note_finished(6, "failed", nil)
eq("short failure unread", unread(6), "failed")
agents.toggle_mark(6, "later")
agents.note_finished(6, "closed", nil)
eq("closed unread gone", unread(6), nil)
eq("closed mark gone", store.later["6"], nil)

-- A snapshot: derived states, counts, and the orders the picker, the widget and the jumps use.
store.unread = { ["12"] = "done", ["13"] = "failed" }
store.urgent = { ["14"] = true }
store.later = { ["15"] = true }
local list = {
	{ pane = 11, state = "working" },
	{ pane = 12, state = "idle" },
	{ pane = 13, state = "idle" },
	{ pane = 14, state = "idle" },
	{ pane = 15, state = "idle" },
	{ pane = 16, state = "waiting_input" },
}
local panes = {}
for i, a in list do
	table.insert(panes, { pane = a.pane, tab = 100 + i, title = "a" .. a.pane })
end
local tabs = {}
for i in list do
	table.insert(tabs, { id = 100 + i, session = 1 })
end
local cx = {
	agents = { list = function(_self)
		return list
	end },
	session = {
		focused = function(_self)
			return 11
		end,
		panes = function(_self)
			return panes
		end,
		tabs = function(_self)
			return tabs
		end,
	},
	sessions = { list = function(_self)
		return { { id = 1, name = "main", host = 0 } }
	end },
	hosts = { list = function(_self)
		return { { id = 0, kind = "local", name = "mac", state = "connected" } }
	end },
	window_key = function(_self)
		return ""
	end,
}
local snap = agents.snapshot(cx :: any)
assert(snap, "snapshot")
eq("rows", #snap.rows, 6)
eq("working", snap.working, 1)
eq("done", snap.done, 1)
eq("failed", snap.failed, 1)
eq("waiting", snap.waiting, 1)
eq("urgent", snap.urgent, 1)
eq("later", snap.later, 1)
eq("complete", snap.complete, true)

local order = {}
for _, r in agents.ordered(snap) do
	table.insert(order, r.pane)
end
-- 우선 first, then waiting, failed, finished, then 나중에, then the rest in Tern's order.
eq("picker order", table.concat(order, ","), "14,16,13,12,15,11")

-- ⌘⌥⇧A goes to agents needing you, waiting first; a 우선 mark alone (14, idle) is not a need.
eq("next attention", (agents.next_attention(snap, 11) :: any).pane, 16)
eq("next attention walks on", (agents.next_attention(snap, 16) :: any).pane, 13)
eq("next done", (agents.next_where(snap, 11, function(r)
	return r.state == "done"
end) :: any).pane, 12)

-- Among those needing you, a 우선 mark goes first: a failed 우선 before a plain waiting one.
store.urgent["13"] = true
local marked = assert(agents.snapshot(cx :: any))
eq("urgent need first", (agents.next_attention(marked, 11) :: any).pane, 13)

-- An agent gone while every host is connected loses its marks.
table.remove(list, 5)
agents.snapshot(cx :: any)
eq("closed agent's later mark pruned", store.later["15"], nil)

if failed > 0 then
	error(`{failed} failed`)
end
print("agents: all passed")
