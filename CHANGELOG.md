# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-11-05

### Features
- every session's tabs, on this machine and remote hosts, are colored by their most urgent agent needing you in Tern's vertical tab list: orange 답변 필요, red 실패, green 완료; working agents leave the tab to Tern's own activity icon
- finished and failed turns stay marked until their agent is focused; work under 2 seconds (omp titling a session) does not count as a finished turn
- `⌘⌥⇧A` jumps to the next agent needing you; `⌘⌥⇧O` opens a picker of every agent; the status line counts waiting, failed, finished, working and later agents
- `⌘⌥⇧L` marks the focused agent to look at later (purple tab, listed first in the picker) and unmarks it; marks survive reloads and go when the agent closes
- tab colors the user set are left alone; `에이전트: 탭 상태 색 끄기/켜기` removes or restores the plugin's colors
