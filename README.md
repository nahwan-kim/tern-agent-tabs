# Agent Tabs for Tern

See which agents need you across local and remote sessions without leaving [Tern](https://stencil.so/tern)'s vertical tab list. Press `⌘⌥⇧A` to jump to the next one.

<img src="images/sidebar.png" width="585" alt="A gold star and tinted row mark API checks as a priority. Garden preview shows a two-pane badge, garden/apps/web and both panes’ full paths on hover.">

- **Pane count:** The **◫ 2** badge under the icon means Garden preview has two panes. Single-pane tabs have no badge.
- **Focused folder:** The second line shows the focused pane's folder (`~` for home). Under `~/projects/<group>/<workspace>/`, it also shows up to two dimmed parent folders, never above the workspace. For example, `~/projects/demo/garden/apps/web` appears as `garden/apps/web` with **web** in brighter text.
- **Full paths:** Hover over a tab to see each pane's full working directory. Long paths wrap, and remote panes show the path on the remote host.

## Install

```sh
tern plugin install github.com/nahwan-kim/tern-agent-tabs
```

If you already cloned the repository, run `tern plugin link .` from its root **instead**.

Install on the **viewing Mac** only. Attached hosts need nothing installed. Windows on this Mac share unread turns, marks, colors and focus information. The phone apps show session colors but do not run the plugin.

## First use

1. Select **Vertical tabs** in the command palette. Use `⌘B` to show or hide the sidebar.
2. Start an agent and switch to another tab. Its color tells you when it needs input or has finished.
3. Press `⌘⌥⇧A` to jump to an agent that needs attention, or `⌘⌥⇧O` to pick from all agents.

## Colors and marks

Each tab takes the color of its most urgent agent. The sidebar adds a matching bar and tints the active row.

| Color | State | Meaning |
| --- | --- | --- |
| Orange | `답변 필요` | Agent is asking a question or waiting for permission |
| Red | `실패` | A turn failed and has not been viewed yet |
| Green | `완료` | A turn finished and has not been viewed yet |
| Blue | `작업 중` | Agent is working; dot pulses (off when Reduce Motion is on) and Tern's label shimmers |
| Purple | `나중에` | Marked to check later when none of the states above apply |
| None | — | Idle and already seen, or exited |

- **Unread persistence:** `완료` and `실패` remain until you focus that agent. A turn ending on an agent focused in another window counts as read even if that window is behind others. Work shorter than 2 seconds (such as omp titling a session after a turn) does not count as a turn.
- **Marks (`우선` and `나중에`):** Both persist until unmarked or the agent closes; focusing or parking the agent does not clear them. An agent can hold at most one mark—marking `우선` clears `나중에`, and vice versa. `우선` adds a gold star to the icon and a subtle gold background to the row. The state bar and dot keep their colors, and the title and path keep their full width.

Parked agents have no tab to color, but stay in the counts, jumps and picker.

## Shortcuts and commands

| Action | Effect |
| --- | --- |
| Click a tab | Switches to that session and tab (Tern's default) |
| `⌘⌥⇧A` | Jumps to the next agent needing you (`우선` first, then the rest; within each: waiting, failed, finished). Repeat to cycle through the most urgent state |
| Click a status-line count, or palette `에이전트: … 에이전트로` | Jumps to and cycles through agents in that state (`우선`, `답변`, `실패`, `완료`, `작업`, `나중에`) |
| `⌘⌥⇧O` | Opens a picker of every agent (`우선`, then needing you, then `나중에`, then the rest) |
| `⌘U` (with config below), `⌘⌥⇧U`, or palette `에이전트: 우선 확인 표시/해제` | Toggles the `우선` mark on the focused agent |
| `⌘⌥⇧L`, or palette `에이전트: 나중에 확인 표시/해제` | Toggles the `나중에` mark on the focused agent. Outside an agent, runs that view's `⌘L` action (browser address bar, code view, or SQLite block), so `⌘L` can be remapped to it (e.g. via Karabiner). Presses within 400 ms count once |
| Palette `에이전트: 탭 상태 색 끄기/켜기` | Clears or restores the plugin's tab colors |
| Palette `사이드바: 넓히기` / `사이드바: 좁히기` / `사이드바: 기본 너비로` | Widens or narrows the vertical tab list by 40px (196–476px) or resets to Tern's 236px via `--vt-w`, shared across windows on this Mac |

## Status line and widget

Add **에이전트** from **Edit widgets…** in the command palette.
The status line counts `우선`, waiting, failed, finished, working, and `나중에` agents in that order. The **에이전트** widget shows `확인 N` for agents `⌘⌥⇧A` visits (red with a failure, orange with a question, else green), `우선 N` when only urgent marks remain, or `에이전트 N`. Clicking or hovering opens a card of up to 32 agents in picker order with `이동`, `우선`, and `나중에` buttons.

## Optional: mark an agent with ⌘U

Merge this binding into `settings.json`. SQLite blocks keep their built-in Underline shortcut.

```json
{
  "keybinds": {
    "cmd+u": ["sqlite.browse.underline", "plugin.agent-tabs.urgent"]
  }
}
```

## Limitations

- **Manual tab colors:** The plugin only changes tabs with no color or one of its own five colors on tabs it painted. However, the slim bar matches by color, so any tab you manually set to orange, red, green, blue, or purple gets the bar too.
- **Unloading and offline hosts:** Disabling or removing the plugin clears its colors from visible tabs via Tern's `unload` event (reloading clears and repaints immediately). Tabs belonging to a remote host that is disconnected at that moment keep their colors.

## Source files

| File | Role |
| --- | --- |
| `window.luau` | Events, commands, tab painting, pane counts, folder labels, hover paths, status line, widget, picker |
| `agents.luau` | Agent state model, unread turns, `우선` and `나중에` marks |
| `format.luau` | IDs, block IDs matching Tern's markup, folder formatting |
| `tabs.css` | State bar, active tint, working pulse, sidebar icons, badges, folder labels and hover card layout |

## Development

**Type-checking on Tern 0.9.56:** `tern plugin types .` can emit two definitions of `PaneEvent`. If `luau-lsp` reports a redefinition followed by unknown globals, check with `grep -n '^export type PaneEvent' tern.d.luau`. Use a compatible, previously generated definition file or regenerate it with a Tern build that fixes the duplicate. This affects static analysis, not plugin installation.

```sh
luau test/agents.test.luau -a "$(cat format.luau)" "$(cat agents.luau)"
tern plugin types . && luau-lsp analyze --definitions=tern.d.luau --platform=standard agents.luau window.luau format.luau
```

`tern plugin types .` generates `tern.d.luau` (gitignored) from your installed Tern build. Tests run against a stub `tern` and pass module sources as arguments because `luau` keeps globals read-only.

## License

[MIT](LICENSE)
