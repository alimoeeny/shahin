---
name: procwatch
description: A passive menubar app that makes the presence of a misbehaving process always visible.
colors:
  signal-orange: "#ff9500"
  system-purple: "adaptive macOS system purple"
  label-idle: "#1d1d1f"
  system-green: "#34c759"
  system-blue: "#007aff"
  secondary-gray: "#8e8e93"
typography:
  title:
    fontFamily: "SF Pro, system font"
    fontWeight: 600
  caption:
    fontFamily: "SF Pro, system font"
    fontWeight: 400
rounded:
  capsule: "9999px"
spacing:
  sm: "4pt"
  md: "12pt"
  lg: "16pt"
components:
  tag-capsule:
    backgroundColor: "{colors.system-blue}"
    textColor: "{colors.system-blue}"
    rounded: "{rounded.capsule}"
    padding: "6pt 2pt"
  row:
    padding: "4pt 12pt"
---

# Design System: procwatch

## 1. Overview

**Creative North Star: "The Quiet Vigil"**

A passive instrument that earns attention only when it deserves it. The app is
most of the time a silently resting thing in the menubar: one dim glyph, no
motion, no shouting. The moment a process misbehaves, the same glyph lights
up in one warm signal and stays lit until things settle. Restraint is the
brand. Decoration is forbidden; warmth is carried by signal orange,
proven-feeling system fonts, and capsule tags that read at a glance.

This system is a macOS SwiftUI app (macOS 13+), not a website. Tokens are
system-adaptive (SF Symbols, SF fonts, system colors), not web palettes.
Every value below is anchored to what the code actually renders.

**Key Characteristics:**
- Passive at rest: idle icon is nearly invisible
- One warm accent (signal orange), used ≤10% of any surface; purple is reserved for memory reasons in rows
- Flat, tonal layering; no shadows, no glassmorphism
- Capsule tags for state, inset list for rows
- Honest data, never invented precision

## 2. Colors

### Primary
- **Warm Signal Orange** (#ff9500): the only warm color. Active menubar icon for either resource, and CPU emphasis in rows (with contrast-adjusted tints).
- **System Purple** (adaptive): memory reason symbols and emphasized measurements in offender rows only. Adjust the tint for legibility against the light and dark list backgrounds.

### Neutral
- **Idle Label** (#1d1d1f, system-adaptive): icon in the passive state — a quiet gray-black. In dark mode the system inverts it; never force white.
- **Secondary Gray** (#8e8e93, system-adaptive): supporting text and quiet metadata (unflagged measurements, PID, terminal). Never body copy.
- **Success Green** (#34c759): empty-state check only. One moment, never decorative.
- **Resolved Blue** (#007aff): the "resolved" tag. Informational, not urgent.

### Named Rules
**The One Accent Rule.** Signal orange appears on ≤10% of any surface and is the only active menubar color. The sole exception is system purple for memory reasons in offender rows; orange and purple may appear together in a row flagged for both. Shapes, words and weight carry the same meaning without color.

**The Quiet-When-Idle Rule.** In the healthy state the UI has no warm color. The icon, the title, the rows: all neutral. The warmth arrives only on anomaly.

## 3. Typography

**Display/body/label font:** SF Pro / system font — no custom fonts. Sizes come from the system styles; no invented pt values.

**Character:** A system's own voice. Calm, precise, warm.

### Hierarchy
- **Title** (.title2 / .title3, weight 600): window title and empty-state heading.
- **Row heading** (.title3, medium): command name.
- **Flagged measurement** (.body, semibold): the number and its resource name, in the appropriate reason color.
- **Supporting text** (.callout or larger): PID, terminal, unflagged measurements, process details, History, and capsule tags (medium).
- **Caption** (.caption, secondary): supporting copy outside those components, such as the version and empty-state explanation.

### Named Rules
**The One-Glance Rule.** The command, PID and flagged measurements must be legible without a second read. Never shrink measurements or other row metadata to a caption.

## 4. Elevation

Flat by default, tonal layering. There are no shadows, glassmorphic blurs, or floating cards. Depth is conveyed by tonal surface contrast and spacing rhythm: window title area, hairline divider, inset list, rows. The single exception is the window's own frame, which is the platform's, not ours.

### Named Rules
**The Flat-By-Default Rule.** Surfaces are flat. Shadows appear only as a response to state (window focus, hover) — never decoratively.

## 5. Components

### Menubar Icon
- **Shape:** 19pt SF Symbol (isTemplate), label color when idle, signal orange when active.
- **Behavior:** passive ↔ active switch on icon state change. Click toggles the window. No badge count in MVP.

### Row (offender list)
- **Shape:** one row per entry, full width, vertical padding 4pt, spacing 12pt between text and tags.
- **Reason:** leading `cpu` or `memorychip` SF Symbol at `.title` scale (about 22 pt); show both if both flagged. Each has a tooltip and accessibility label naming the reason.
- **Content:** command at `.title3`; truncate long names in the middle, show the full command on hover and reserve width for actions. PID and terminal are secondary `.callout`. Measurements name the resource (e.g. “98% CPU” and “6.2 GB memory”), flag first, CPU first if both flag. Memory uses MB below 1 GB and GB from 1 GB up.
- **State:** resolved rows keep the last readings and reason, using a secondary heading, muted background and slightly dimmed reason ink rather than fading the whole row. Keep text, controls and tags readable in light and dark mode. The blue “resolved” capsule has a secondary age beside it, such as “2m ago”. Resolved rows sit below active rows and clear after one hour; keep only the 20 most recently resolved. New active rows join the end of the active group so existing active rows keep their relative order. The “whitelisted” capsule stays secondary.
- **Kill failure:** show the reason briefly below the row’s measurements in secondary callout text, for example “Kill failed: not permitted”. No extra alert or offer to use admin rights.

### Capsule Tag
- **Shape:** capsule (full radius), background = color at 15% opacity, text = same color, weight 500.
- **Content:** one lowercase word ("resolved", "whitelisted").

### Whitelist List
- **Shape:** a small flat popover (about 380x300), opened from the footer "Whitelist (N)" button or the icon's right-click "Manage Whitelist…" item. Not a settings screen.
- **Content:** title "Whitelist" (.title3, weight 600), one caption line explaining that a whitelisted name mutes every process with that name, then an inset list with one row per key. Each row: the key (.body, truncate middle, full key on hover) and a small "Remove" button.
- **Empty state:** one calm secondary line, "Nothing whitelisted". No buttons.
- **Behavior:** removing an entry takes effect on the next scan. The row whitelist button names its coverage ("Whitelist all 'node'" / "Remove 'node' from whitelist") in its tooltip and accessibility label.

### Empty State
- **Shape:** centered, min 480x300.
- **Content:** 40pt green check + "No resource hogs detected" (title3) + one caption line of explanation. No buttons.
- **First window after launch or wake:** show a single secondary line, "Still measuring resource use…", instead of the empty-state check and copy (or above any retained rows).

### Window
- **Shape:** titled, closable, miniaturizable and resizable; AppKit autosaves its size and position; content via NSHostingView.
- **Behavior:** close hides, never destroys. Standard Cmd-W, Cmd-Q and Cmd-C use the system responder chain. The app stays menu-bar-only.
- **Open at login:** the footer switch follows macOS. Failure and approval messages sit directly below the footer controls; only approval offers a button to open Login Items in System Settings.

## 6. Do's and Don'ts

### Do
- **Do** keep the icon nearly invisible at rest; the idle glyph is whitish/quiet, never bright black.
- **Do** use the one warm signal orange sparingly, ≤10% of any surface.
- **Do** keep quiet metadata readable in `.callout`; use semibold `.body` for flagged numbers.
- **Do** close/hide the window without destroying state.
- **Do** write control-rich, one-glance copy: command + pid, never "process 1234".
- **Do** let resolved rows stay visible and dimmed with a blue "resolved" capsule, without fading actionable controls or quiet metadata.

### Don't
- **Don't** use glassmorphism, gradients, decorative shadows, or gradient text. Never.
- **Don't** turn this into a dashboard or landing page. No card grids, no hero metrics, no bento layouts.
- **Don't** put buttons in the empty state. An empty state is one check + one line + one caption.
- **Don't** alert beyond the menubar active state. No macOS alerts, no badges, no notification toasts in MVP.
- **Don't** invent hover animations or spring physics. Flat and immediate.
- **Don't** use custom fonts; system SF Pro only.
- **Don't** draw decorative attention with the icon in the healthy state. A quiet icon is the product.
