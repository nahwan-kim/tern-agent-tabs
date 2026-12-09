# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.3.1] - 2026-12-10

### Fixed
- a click on the `에이전트` widget opens its card instead of jumping to an agent, so the card's buttons can be reached without resting the pointer on it; the status segments and ⌘⌥⇧A still jump

## [0.3.0] - 2026-12-09

### Features
- palette `사이드바: 넓히기`, `사이드바: 좁히기` and `사이드바: 기본 너비로` widen or narrow the vertical tab list by 40px (196–476px) or put back Tern's 236px, which Tern itself offers no way to change; the panes move over with it, and every window on the Mac keeps the same width
- an `에이전트` widget for the widget bar (`agent-tabs/agents`): `확인 N` for the agents ⌘⌥⇧A walks through, `우선 N` when only marks are left, else `에이전트 N`, and a card listing every agent in the picker's order with `이동`, `우선` and `나중에` buttons

### Fixed
- turning the plugin off or removing it takes its colors off the tabs (Tern's `unload` event), so a removed plugin no longer leaves colored tabs behind

### Changed
- the picker and the widget card share one order (`agents.ordered`); a test (`test/agents.test.luau`) covers the agent model's turns, marks and orders, and the code type-checks cleanly with luau-lsp

## [0.2.0] - 2026-11-09

### Fixed
- a finished turn's green no longer sticks after you read it when a second Tern window is open: windows share unread turns, and a window no longer prunes the colors and marks of tabs only another window shows (those colors then read as yours and never cleared)
- with two windows open, a tab no longer loses its color to a window that still shows the color before the last change (working blue turning finished green): one of the plugin's colors on a tab it colored stays the plugin's, and windows no longer overwrite each other's color records
- a turn that ends on an agent another window focuses no longer flashes green in this one
- parking an agent no longer clears its 나중에 mark and unread turn, or drops it from the counts, jumps and picker
- `⌘⌥⇧A` reaches every agent in the most urgent state instead of going back and forth between two, and says so when the only one is the agent you are on
- a blip with no work seen before it (omp titling a session) no longer counts as a finished turn, and a turn read right as it ended no longer comes back unread
- closing a tab or block removes its color, mark and unread record at once, also while a remote host is away
- turning the colors off also clears tabs that come into sight later (a host reconnecting)
- an agent with an empty title shows as "agent" in the picker
- the working pulse stops with Reduce Motion on, and Tern's drop and multi-pick highlights show over the active row's tint

### Features
- the vertical tab list shows each tab's folder (the last part of its focused block's path, `~` for home) under its title, for remote hosts' tabs too
- `⌘⌥⇧U` (or `⌘U` through a `keybinds` entry, which leaves SQLite blocks their Underline) marks the focused agent 우선, to look at first: its tab keeps its state color and its icon gets a red ring and "우선" before its folder; `⌘⌥⇧A` and the picker take marked agents first, the status line counts them and its count jumps to them; an agent holds one of 우선 and 나중에 at most
- the vertical tab list marks an agent's row with a slim bar in its state color beside Tern's dot and tints the active tab in it; a working agent's dot pulses, and working agents now color their tab blue
- each status-line count jumps to the next agent in its own state (palette `에이전트: … 에이전트로`), walking through all of them when pressed again
- the look-later key does what `⌘L` does outside an agent (a browser's address field, a code view's or SQLite block's own `⌘L`), so `⌘L` can be remapped to it; presses within 400 ms count once, since a remapped key can arrive several times per press

### Changed
- the picker lists agents marked 나중에 after those needing you instead of first

## [0.1.0] - 2026-11-05

### Features
- every session's tabs, on this machine and remote hosts, are colored by their most urgent agent needing you in Tern's vertical tab list: orange 답변 필요, red 실패, green 완료; working agents leave the tab to Tern's own activity icon
- finished and failed turns stay marked until their agent is focused; work under 2 seconds (omp titling a session) does not count as a finished turn
- `⌘⌥⇧A` jumps to the next agent needing you; `⌘⌥⇧O` opens a picker of every agent; the status line counts waiting, failed, finished, working and later agents
- `⌘⌥⇧L` marks the focused agent to look at later (purple tab, listed first in the picker) and unmarks it; marks survive reloads and go when the agent closes
- tab colors the user set are left alone; `에이전트: 탭 상태 색 끄기/켜기` removes or restores the plugin's colors
