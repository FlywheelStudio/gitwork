# WIP — Phase 6: Mac app v1

Branch `feature/mac-app` (worktree `../gitwork-mac`). Owner request, 2026-12-08: "build gitwork as a
macos app. make it LIGHTNING fast, low CPU usage. like flo-state." Decision 039 records the scope.

## Goal

A native Mac app for a Gitwork server (any self-hosted instance): sign in, list, kanban, docs editor,
offline reads, doc drafts. Exit check (spec Phase 6): the round-trip fixture suite passes in Swift.

## Approach

- `apps/mac`: one SwiftPM package, as flo-state does. No Xcode project, no SwiftUI, no web view, no
  third-party packages. `scripts/bundle.sh` assembles and signs the `.app`.
- `GitworkCore` (Foundation only): models, API client, store, the text and frontmatter port, keymap.
- `GitworkApp` (AppKit + TextKit 2): windows, sidebar, list, kanban, task panel, docs tree, editor,
  command menu.
- Auth: email code → `POST /api/auth/sign-in/email-otp` → `set-auth-token` header → Keychain,
  keyed by server. Bearer on `/api/v1`. Proven with curl on 2026-12-08: a POST without `Origin`
  passes Better Auth's origin check; the bearer token works on GET and POST.
- Keymap: `packages/core/scripts/export-keymap.mjs` writes `KeymapData.swift`; `--check` runs in CI.

## Build log

- 2026-12-08: SwiftPM build output goes to `~/Library/Caches/gitwork-mac` (`--scratch-path`), out of
  iCloud's reach.
- 2026-12-08: text + frontmatter port over UTF-16 offsets (`NSString`, `NSRegularExpression`).
  All 19 fixture cases pass at the string level. Mutation check: dropping the strict UTF-8 check fails
  `invalid-utf8`, so the suite can fail.

## Open questions

- Sparkle: the conventions say to ask before adding an SDK. v1 ships with no updater code; release
  script ready for it.
