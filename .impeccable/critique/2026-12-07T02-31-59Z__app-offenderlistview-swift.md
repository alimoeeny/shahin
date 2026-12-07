---
target: App/OffenderListView.swift
total_score: 24
p0_count: 2
p1_count: 2
timestamp: 2026-12-07T02-31-59Z
slug: app-offenderlistview-swift
---
# procwatch UI/UX Critique

## Heuristic / Nielsen Scoring (0–4 each)

| # | Heuristic | Score | Key Issue |
|---|-----------|-------|-----------|
| 1 | Visibility of System Status | 2/4 | Icon shows state; silent error path; no "scanning" indicator; no freshness signal |
| 2 | Match System / Real World | 3/4 | SF Symbols, system styles, real copy — "pid 123", "%cpu", "MB" all natural |
| 3 | User Control and Freedom | 2/4 | Close hides window, but no shortcuts/escapes; no acknowledge/whitelist yet |
| 4 | Consistency and Standards | 3/4 | System fonts + capsule tags + SF Symbols — consistent throughout |
| 5 | Error Prevention | 2/4 | No guardrails; retention toggle is plain; kill flow not yet built (roadmap) |
| 6 | Recognition Rather than Recall | 4/4 | Command+pid+cpu+RSS+tags all visible; empty state explains itself |
| 7 | Flexibility and Efficiency | 2/4 | No shortcuts, no bulk ops — one rigid window (thin by design) |
| 8 | Aesthetic and Minimalist | 3/4 | Clean, flat, focused; but idle icon is loud black; title bar plain |
| 9 | Error Recovery | 2/4 | No visible error state; silent catch quiets the icon, no explanation |
| 10 | Help and Documentation | 1/4 | No in-app hints, no accessibility help, no docs link |
| **Total** | | **24/40 — Acceptable** | Significant improvements needed before users are happy |

## Anti-Patterns Verdict

**LLM assessment**: Not AI-slop. The design is flat, system-native, and restrained — no glassmorphism, no gradient text, no card grids. It reads as a deliberately quiet Mac tool. The one template-adjacent tell: the green-check empty state ("No resource hogs detected") is a bog-standard SwiftUI empty-state pattern — not offensive, but unremarkable. The empty-state title is title3 + title2 mix (descending weight), which reads slightly awkward.

**Deterministic scan**: NOT APPLICABLE — `npx impeccable detect` requires HTML/JSX/TSX/Vue/Svelte markup or a live web page. This is a SwiftUI/AppKit executable with no markup files; the detector cannot run on these targets. Reported honestly, not skipped quietly.

**Visual overlays**: N/A — no browser surface.

## Cognitive Load
Very low by design. One title line, one list, a few tags per row. Options per row: 0 today (controls come in tasks 6–8); 0–4 by design intent. No progressive-disclosure burden. 0–1 = low (good).

## What's Working

1. **One-glance signal**: the passive→active icon is the product's core promise, and it works. The tint and symbol change are instant and legible.
2. **Empty state is honest**: a single green check, a one-line label, one caption line of context. Nothing decorative, nothing noisy. It says what the app does and when it's empty.
3. **Rows read fast**: command + pid on the first line, cpu/RSS on the second, tags pinned to the right. Recognition over recall everywhere.

## Emotional Journey

- **Peak**: the active icon (alarm moment). Earns its attention: orange, tint, loud. Good.
- **Peak-end**: unset — the window has one view and no ending yet. Not a failure of the current state; a roadmap question.
- **Valleys**: first launch (black glyph + no explanation of what the icon means) and any failure state (silent icon-quieting → user cannot tell if procwatch is healthy or broken).

## Priority Issues

### P0 — Idle icon is loud black
The passive icon uses `.labelColor` (near-black in light mode) — exactly the anti-pattern the user's own spec says the icon should avoid when idle ("should not draw too much attention"). A healthy app shouldn't look like a problem. **Fix**: tint the idle icon a whitish/light gray (`.systemGray` / `.tertiaryLabelColor`) in both modes. **Command**: `/impeccable colorize` (or a direct token fix, it's one line).

### P0 — Collection failure is invisible
The `catch` block in AppModel quiets the icon and swallows the error. If `/bin/ps` fails, the app silently looks healthy — user cannot tell procwatch is dead. **Fix**: distinguish idle from failed. E.g., pick a distinct failure symbol (or a small warning badge) when collection errors. **Command**: direct fix in AppModel + StatusIconController.

### P1 — Gesture undiscoverable
Clicking the menubar icon toggles the window, but nothing tells the user that's the action. The tooltip says "procwatch — idle" with no hint. **Fix**: tooltip copy ("open window"), or a visible affordance in the window title. **Command**: `/impeccable clarify`.

### P1 — No freshness signal in-app
The window shows nothing about how recently data was collected. The user has to trust the icon. A one-line "scanned 2s ago" (small, secondary) would turn passive trust into earned trust. **Fix**: cap the scan frequency display, add to the window header. **Command**: `/impeccable harden`.

### P2 — Title bar is plain
The window shows only "procwatch" in title2. The icon glyph (SF Symbol) next to it would give the window a stronger visual identity and echo the menubar. **Fix**: small symbol + title row. **Command**: `/impeccable layout`.

### P3 — Copy: "No resource hogs detected"
Fine as-is, but "Nothing resource-intensive detected" or "Nothing exceeding thresholds" would say what the app actually does (thresholds, window fraction), not just that something is wrong. **Fix**: one word-choice change. **Command**: `/impeccable clarify`.

## Persona Red Flags

### Calm power user (the stated user — self-monitoring macOS owner)
- **No keyboard accelerator**: launch → click icon → window → scroll. No shortcut to toggle the window. (Minor for now; roadmap.)
- **Icon loud when idle**: reported by the user themselves — this lands exactly here.
- **Failure is invisible**: a broken collector looks like a healthy idle app. Trust issue.

### First-time user (never seen this app)
- **Black glyph at rest**: looks alarming — "is my machine sick?" Diagnosis: it isn't; the healthy state needs a whitish idle.
- **No hint that the icon opens the window**: discovery problem. The tooltip is the only cue and helps only after hover.
- **Empty state copy is decent but abstract**: "Monitoring all processes." means something to a developer; to a general audience it's opaque. Acceptable for the stated user.

### Busy user at alarm time (CPU hog detected)
- **One glance**: orange icon. Great.
- **Icon is the only signal**: no background audio/alert — by design (no alerts MVP). Roadmap.
- **Window opens, shows list**: fine; but rows lack an explicit action yet (Tasks 6–8). Band-aid for the roadmap, not the critique.

## Minor Observations

- Icon symbol (`waveform`) reads as "activity" — good. Active state (`waveform.circle.fill`) is subtle but consistent; consider `waveform.circle.fill` + orange (current) or `bolt.circle.fill` for urgency.
- No badge count of offender number in the icon. Tiny capsule next to the glyph would communicate urgency size — worth an M-3+ decision.
- List rows use `.listStyle(.inset)` — good. Padded tap targets are fine for macOS.
- `procwatch` title uses weight 600 via .title2 — fine.
- Caption typography (.caption + .secondary) is consistent.
- Tooltip: "procwatch — idle" / "procwatch — offender(s) detected" — the active tooltip reads oddly ("offender(s)").

## Questions to Consider

- Should the healthy state be even quieter — like a system-menu-style tooltip rather than a tool-tip at all?
- Should the active icon be orange only, or orange with a subtle pulse on first entry? (Motion question; the design spec forbids bounce but allows purposeful motion.)
- Should the window auto-open on transition from healthy → active? The spec says "click → window", but an auto-open on first alarm would shorten the feedback loop.
- Should there be a small offender count next to the icon?
