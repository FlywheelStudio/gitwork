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

- 2026-12-08: app runs against `pnpm dev` + `packages/db/scripts/seed-demo.ts` (2,000 tasks, 2 docs).
  Sign-in proven through the `gitwork://sign-in` link: the app verified the code, stored the token in
  the Keychain, and cached me, board and docs.
- 2026-12-08: measured (release build, arm64, 2,000-task board):
  - warm launch: `didFinishLaunching` 232–259 ms, first rows painted 263–287 ms (from the disk cache);
    the first launch after a rebuild costs ~1.2 s (macOS checks the new binary once);
  - app in the background: 0.01 s CPU in 60 s; no timers run;
  - active, polling every 5 s (`--perf-active`): 0.04 s CPU in 60 s, 12 requests, all 304;
  - memory: 25–31 MB physical footprint; app bundle 1.0 MB.
- 2026-12-08: local builds sign with `SIGN_IDENTITY` (Apple Development) so the Keychain keeps
  trusting rebuilds; an ad-hoc signature changes every build and makes the Keychain ask again.
- 2026-12-08: editor round trip: all 19 fixtures through the TextKit 2 `DocTextView` pass. Mutation
  check: a separator that is always LF fails `crlf` and `frontmatter-crlf-add`.

## Open questions

- Sparkle: the conventions say to ask before adding an SDK. v1 ships with no updater code; release
  script ready for it.
