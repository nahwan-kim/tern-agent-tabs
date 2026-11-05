# Agent Tabs for Tern

A [Tern](https://stencil.so/tern) plugin that shows every agent's state in Tern's own vertical tab list: every
session, on this machine and on attached remote hosts, colored by what its agents are doing, one click away.

## What it shows

Turn on Tern's vertical tabs (`tabs` in `settings.json`, or the palette's Vertical tabs). The list is part of
the window, not of a tab, so it stays put when you switch sessions; `⌘B` shows and hides it.

Each tab gets the color of its most urgent agent:

| Color | State | Meaning |
| --- | --- | --- |
| orange | 답변 필요 | The agent asks a question or waits for a permission |
| red | 실패 | A turn failed and you have not looked at it yet |
| green | 완료 | A turn finished and you have not looked at it yet |
| purple | 나중에 | You marked the agent to look at later, and nothing above applies |
| none | 작업 중, 대기, 종료됨 | Working (Tern's tab icon shows that), idle and already seen, or exited |

"완료" and "실패" stay until you focus that agent: a finished turn you have not read is not lost among idle ones.
Work shorter than 2 seconds (omp titling a session after a turn) is not a turn and marks nothing.
A "나중에" mark stays until you unmark it or the agent closes; focusing the agent does not clear it.
The status line counts agents waiting, failed, finished, working and marked for later.

A tab color you set yourself is yours: the plugin only changes tabs that have no color or the color it gave
them. Tab colors are session state, so other windows and the phone app show them too.

## Using it

| Action | Effect |
| --- | --- |
| Click a tab in the list | Switches to that session and tab (Tern's own behavior) |
| `⌘⌥⇧A`, or a status-line count | Jumps to the next agent needing you: waiting, then failed, then finished |
| `⌘⌥⇧O` | A picker of every agent: marked for later first, then those needing you |
| `⌘⌥⇧L`, or palette `에이전트: 나중에 확인 표시/해제` | Marks the focused agent to look at later, or unmarks it |
| Palette `에이전트: 탭 상태 색 끄기/켜기` | Removes the plugin's colors, or brings them back |

## Install

```sh
tern plugin install github.com/nahwan-kim/tern-agent-tabs
```

Or, to work on it, clone the repo and `tern plugin link .` from it.

Only the window half exists, so remote hosts need nothing installed. A desktop window paints the colors; the
phone apps run no plugin of their own and show the colors they receive.

Install it on one machine and keep one desktop window per set of sessions: two windows painting the same tabs
each track unread turns on their own, so one could repaint a turn the other has already shown you.

Before removing the plugin, run `에이전트: 탭 상태 색 끄기/켜기` once: Tern has no unload hook, so colors the
plugin set otherwise stay on the tabs.

## Files

| File | Holds |
| --- | --- |
| `window.luau` | Wiring: events, commands, tab painting, status line, the picker |
| `agents.luau` | The agent model: derived states, unread finished turns, later marks |
| `format.luau` | Exact ids |

For type checking, `tern plugin types .` writes `tern.d.luau` (ignored by git) for luau-lsp.

## License

MIT
