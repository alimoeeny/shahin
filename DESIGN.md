---
name: procwatch
description: A passive menubar app that makes the presence of a misbehaving process always visible.
colors:
  signal-orange: "#ff9500"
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
brand. Decoration is forbidden; warmth is carried by the single accent,
proven-feeling system fonts, and capsule tags that read at a glance.

This system is a macOS SwiftUI app (macOS 13+), not a website. Tokens are
system-adaptive (SF Symbols, SF fonts, system colors), not web palettes.
Every value below is anchored to what the code actually renders.

**Key Characteristics:**
- Passive at rest: idle icon is nearly invisible
- One warm accent (signal orange), used ≤10% of any surface
- Flat, tonal layering; no shadows, no glassmorphism
- Capsule tags for state, inset list for rows
- Honest data, never invented precision

## 2. Colors

### Primary
- **Warm Signal Orange** (#ff9500): the one accent. The only warm color. Active menubar icon, the active-row emphasis. Used sparingly — its rarity is the point.

### Neutral
- **Idle Label** (#1d1d1f, system-adaptive): icon in the passive state — a quiet gray-black. In dark mode the system inverts it; never force white.
- **Secondary Gray** (#8e8e93, system-adaptive): caption text, metadata (cpu/RSS/pid). Never body copy.
- **Success Green** (#34c759): empty-state check only. One moment, never decorative.
- **Resolved Blue** (#007aff): the "resolved" tag. Informational, not urgent.

### Named Rules
**The One Accent Rule.** Signal orange appears on ≤10% of any surface. If more than one accent color appears on screen, one of them is wrong.

**The Quiet-When-Idle Rule.** In the healthy state the UI has no warm color. The icon, the title, the rows: all neutral. The warmth arrives only on anomaly.

## 3. Typography

**Display/body/label font:** SF Pro / system font — no custom fonts. Sizes come from the system styles; no invented pt values.

**Character:** A system's own voice. Calm, precise, warm.

### Hierarchy
- **Title** (.title2 / .title3, weight 600): window title and empty-state heading.
- **Body** (system body, weight 400): row command names.
- **Caption** (.caption, weight 400, secondary gray): cpu/RSS metadata.
- **Label** (.caption2, weight 500): capsule tags, weight emphasis.

### Named Rules
**The One-Glance Rule.** The heading of a row (command + pid) must be legible at 12pt without a second read. Everything else is a caption.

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
- **Content:** command name (body weight) + "pid N" (caption, secondary). Metadata line: "cpu % cpu   RSS MB" (caption, secondary). Reason caption: "high CPU", "high memory", or "high CPU and high memory". Resolved rows keep their last reason.
- **State:** active row at full opacity; resolved row at 0.65 opacity; capsule "resolved" tag (blue); capsule "whitelisted" tag (secondary).

### Capsule Tag
- **Shape:** capsule (full radius), background = color at 15% opacity, text = same color, weight 500.
- **Content:** one lowercase word ("resolved", "whitelisted").

### Empty State
- **Shape:** centered, min 480x300.
- **Content:** 40pt green check + "No resource hogs detected" (title3) + one caption line of explanation. No buttons.
- **First window after launch or wake:** show a single secondary line, "Still measuring resource use…", instead of the empty-state check and copy (or above any retained rows).

### Window
- **Shape:** titled, closable, miniaturizable; snaps via frameAutosave; content via NSHostingView.
- **Behavior:** close hides, never destroys.

## 6. Do's and Don'ts

### Do
- **Do** keep the icon nearly invisible at rest; the idle glyph is whitish/quiet, never bright black.
- **Do** use the one warm signal orange sparingly, ≤10% of any surface.
- **Do** render metadata as captions, not body copy.
- **Do** close/hide the window without destroying state.
- **Do** write control-rich, one-glance copy: command + pid, never "process 1234".
- **Do** let resolved rows stay visible but dimmed (opacity 0.65) with a blue "resolved" capsule.

### Don't
- **Don't** use glassmorphism, gradients, decorative shadows, or gradient text. Never.
- **Don't** turn this into a dashboard or landing page. No card grids, no hero metrics, no bento layouts.
- **Don't** put buttons in the empty state. An empty state is one check + one line + one caption.
- **Don't** alert beyond the menubar active state. No macOS alerts, no badges, no notification toasts in MVP.
- **Don't** invent hover animations or spring physics. Flat and immediate.
- **Don't** use custom fonts; system SF Pro only.
- **Don't** draw decorative attention with the icon in the healthy state. A quiet icon is the product.
