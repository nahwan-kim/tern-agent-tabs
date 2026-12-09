# Agent Tabs for Tern

A [Tern](https://stencil.so/tern) plugin that shows every agent's state in Tern's own vertical tab list: every
session, on this machine and on attached remote hosts, colored by what its agents are doing, one click away.

## What it shows

Turn on Tern's vertical tabs (`tabs` in `settings.json`, or the palette's Vertical tabs). The list is part of
the window, not of a tab, so it stays put when you switch sessions; `⌘B` shows and hides it.

Each tab gets the color of its most urgent agent. In the vertical tab list its row gets a slim bar in that
color beside Tern's colored dot (`tabs.css`), and the active tab is tinted in it:

| Color | State | Meaning |
| --- | --- | --- |
| orange | 답변 필요 | The agent asks a question or waits for a permission |
| red | 실패 | A turn failed and you have not looked at it yet |
| green | 완료 | A turn finished and you have not looked at it yet |
| blue | 작업 중 | The agent is working; its dot pulses (not with Reduce Motion on) and Tern's label shimmers |
| purple | 나중에 | You marked the agent to look at later, and nothing above applies |
| none | | Idle and already seen, or exited |

"완료" and "실패" stay until you focus that agent: a finished turn you have not read is not lost among idle ones.
A turn that ends on an agent another window focuses counts as read too, even when that window is behind others.
Work shorter than 2 seconds (omp titling a session after a turn) is not a turn and marks nothing.
A "나중에" mark stays until you unmark it or the agent closes; focusing the agent does not clear it, and neither
does parking it (a parked agent has no tab to color, but it stays in the counts, the jumps and the picker).
A "우선" mark (look at this agent first) lasts the same way but leaves the tab its state color: the row's icon gets
a red ring and its folder line reads "우선 · folder". An agent holds one mark at most; marking it 우선 takes its
나중에 off, and the other way round.
The status line counts agents marked 우선, then those waiting, failed, finished, working and marked for later.

The plugin also offers an **에이전트** widget (palette › Edit widgets…, or `tern ctl widgets set … agent-tabs/agents`).
It reads `확인 N` for the agents `⌘⌥⇧A` walks through (in red with a failure, orange with a question, else green),
`우선 N` when only marks are left, else `에이전트 N`; a click runs that jump or the picker. Resting the pointer on it
shows a card of every agent in the picker's order (32 at most), each row with `이동`, `우선` and `나중에` buttons
that go to the agent or mark and unmark it.

A tab color you set yourself is yours: the plugin only changes tabs that have no color, or one of its five colors
on a tab it colored. Tab colors are session state, so other windows and the phone app show them too. The bar
goes by color, so a tab you color orange, red, green, blue or purple yourself gets it too.

Under each tab's title the list shows the folder its focused block works in (the last part of the path, `~` for
home), for remote hosts' tabs too. Tern's row has a single line, so the plugin adds it with CSS keyed on each
block (`tabs.css` and a `folders` sheet it keeps up to date) and makes the rows a little taller.

## Using it

| Action | Effect |
| --- | --- |
| Click a tab in the list | Switches to that session and tab (Tern's own behavior) |
| `⌘⌥⇧A` | Jumps to the next agent needing you: those marked 우선 first, then the rest; in each, waiting, then failed, then finished. Pressed again, it walks through every agent in the most urgent state |
| A status-line count, or palette `에이전트: … 에이전트로` | Jumps to the next agent in that count's state (우선, 답변, 실패, 완료, 작업, 나중에); pressed again, it walks through all of them |
| `⌘⌥⇧O` | A picker of every agent: marked 우선 first, then those needing you, then marked for later, then the rest |
| `⌘U` (with the `keybinds` entry below) or `⌘⌥⇧U`, or palette `에이전트: 우선 확인 표시/해제` | Marks the focused agent to look at first, or unmarks it |
| `⌘⌥⇧L`, or palette `에이전트: 나중에 확인 표시/해제` | Marks the focused agent to look at later, or unmarks it. Outside an agent it does what `⌘L` does there (a browser's address field, a code view's or SQLite block's own `⌘L`), so `⌘L` can be remapped to it (Karabiner). Presses within 400 ms count once |
| Palette `에이전트: 탭 상태 색 끄기/켜기` | Removes the plugin's colors, or brings them back |
| Palette `사이드바: 넓히기` / `사이드바: 좁히기` / `사이드바: 기본 너비로` | Widens or narrows the vertical tab list by 40px (196–476px), or puts back Tern's 236px. Tern has no setting or handle for it; the plugin sets Tern's `--vt-w`, the panes move over with it, and every window on this Mac takes the same width |

Tern binds `⌘U` to Underline in SQLite blocks, and a default binding keeps a plugin's key off it, so the plugin's
own key is `⌘⌥⇧U`. To mark with `⌘U`, add this to `keybinds` in `settings.json`; a SQLite block still underlines,
and everywhere else `⌘U` marks:

```json
"keybinds": {
	"cmd+u": ["sqlite.browse.underline", "plugin.agent-tabs.urgent"]
}
```

## Install

```sh
tern plugin install github.com/nahwan-kim/tern-agent-tabs
```

Or, to work on it, clone the repo and `tern plugin link .` from it.

Only the window half exists, so remote hosts need nothing installed. A desktop window paints the colors; the
phone apps run no plugin of their own and show the colors they receive.

Install it on one machine. Every window there shares the unread turns, the marks, the plugin's colors and which
agent each window focuses, so a turn you read in one window stops showing in the others, and a window never
drops another's colors.

Turning the plugin off or removing it takes its colors off the tabs it can see (Tern's `unload` event); a reload
takes them off and paints them again at once. Tabs of a remote host that is away at that moment keep theirs.

## Files

| File | Holds |
| --- | --- |
| `window.luau` | Wiring: events, commands, tab painting, folder lines, status line, the picker |
| `agents.luau` | The agent model: derived states, unread finished turns, 우선 and 나중에 marks |
| `format.luau` | Exact ids, block ids as Tern's markup writes them, folder names |
| `tabs.css` | The vertical tab list's state bar, active tint, working pulse and folder line |

## Develop

```sh
luau test/agents.test.luau -a "$(cat format.luau)" "$(cat agents.luau)"
tern plugin types . && luau-lsp analyze --definitions=tern.d.luau --platform=standard agents.luau window.luau format.luau
```

`tern plugin types .` writes `tern.d.luau` (ignored by git) for the installed Tern's API. The test runs the agent
model against a stand-in `tern`; `luau` keeps its globals read-only, so the test loads the modules from their
sources.

## License

MIT
