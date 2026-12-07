# Product

## Register
product

## Users
A self-monitoring developer (power-user macOS owner) who wants a passive
presence on their own machine. Rarely in the app itself; glances at the
menubar more often. When the icon lights up, they want to (a) see what is
misbehaving, (b) act fast: acknowledge, whitelist, or kill it — without
context-switching into a dashboard.

## Product Purpose
Passive menubar presence with fast, explicit control. The app watches
processes continuously, makes the presence of a misbehaving process always
visible as an active menubar icon, and gives the user a single window to
inspect, whitelist, acknowledge, and kill offenders. The CLI remains a
thin shell for scripts; the menubar app is the product.

## Brand Personality
Warm & delightful, exemplarily a Mac App. Calm by default, urgent by
exception: a quiet icon when nothing is wrong, one warm accent (orange)
that appears the moment a process misbehaves. Precise, legible, no
decoration, no playfulness beyond warmth. Every control answers the next
question immediately.

## Anti-references
- Not a dashboard. Not a landing page. Not a monitoring SaaS.
- No glassmorphism, gradients, decorative shadows.
- No modal-first flows; controls where the user already is.
- No empty filler: an empty state is one calm line + one green check, not
  a wall of onboarding.
- No alerts beyond the menubar active state (per spec).

## Design Principles
- Passive at rest. The icon is nearly invisible when healthy.
- One glance, one decision: icon state tells the story; the window is
  only needed when it lights up.
- Actions are reversible and explicit: acknowledge, whitelist, kill.
- Honest data, no invented precision: show what is actually known.
- The UI must earn its warmth through speed and clarity, not decoration.

## Accessibility & Inclusion
- Respect reduced motion (no bounce animations; quick fades only).
- Contrast-rich active state (warm orange on dark) and a dimmed-but-elegant
  idle icon (whitish, not loud black) — see icon-color decision.
- Standard macOS controls (system Material, SF Symbols) with system
  fonts; no custom fonts.
