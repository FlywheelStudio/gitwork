# 041 — Liquid Glass by default; styles and themes per user

Date: 2026-12-08 · Status: Accepted

## Context
The owner wants Gitwork to match Apple's Liquid Glass design by default and to let each user
customize it. The owner named the Rex terminal's style options as the model.

## Decision
- The default look is Liquid Glass, on chrome only (sidebar, toolbar, popovers, command menu, side
  panel). Content (rows, cards, timeline, editor) stays opaque.
- Each user picks an appearance, a light theme, a dark theme, a style (Glass, Tinted Glass, Solid,
  System, Classic), a density, an accent, and the sidebar text size and position. The server
  stores the options per user, so the web and Mac apps match.
- Gitwork follows Rex's option model only. Its themes and material values are its own. It copies
  no Rex theme names, colors or files.
- Accessibility settings (Reduce Transparency, Increase Contrast) force the Solid style.
- The spec is [design.md](../design.md).

## Alternatives considered
- **One fixed look:** less to build and test, but not what the owner asked for.
- **Ship Rex's theme catalog:** rejected. It is Superlogical's work, and Gitwork is AGPL code.
- **Glass on content too:** rejected. Apple's guidance forbids it, and a blur over the
  virtualized list costs frames.

## Consequences
- New table `user_preferences` and `GET`/`PUT /api/v1/me/preferences`.
- The pre-paint script reads a `gw_ui` cookie, so the page does not flash the wrong theme.
- The speed budgets must hold with Glass on.
- Liquid Glass on the Mac needs macOS 26. The Mac app keeps macOS 14 with an `NSVisualEffectView`
  fallback unless the owner raises the minimum (open question in design.md).
