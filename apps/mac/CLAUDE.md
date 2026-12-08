# Gitwork for Mac

Native macOS client for any Gitwork server: list, kanban, task panel, docs editor, offline reads and
doc drafts. AppKit + TextKit 2, macOS 26+. Talks only to `/api/v1` and Better Auth. Decisions 013, 040, 042.

## Commands

Run from `apps/mac`. Build output goes outside iCloud (`~/Library/Caches/gitwork-mac`).

```bash
swift test --disable-index-store --scratch-path ~/Library/Caches/gitwork-mac   # or: pnpm test:mac (repo root)
swift build --disable-index-store --scratch-path ~/Library/Caches/gitwork-mac
SIGN_IDENTITY="Apple Development: …" scripts/bundle.sh   # → ~/Library/Caches/gitwork-mac/dist/Gitwork.app
open ~/Library/Caches/gitwork-mac/dist/Gitwork.app
node ../../packages/core/scripts/export-keymap.mjs        # after any change to packages/core/src/keymap.ts
```

- Sign local builds with `SIGN_IDENTITY` (an Apple Development certificate). An ad-hoc signature
  changes on every build, so the Keychain asks again for the session token.
- `DEVELOPER_ID` signs a release build (hardened runtime, timestamp). `ARCHS` defaults to
  `arm64 x86_64`; `VERSION` and `BUILD` fill Info.plist.
- `--perf` prints launch timings; `--perf-active` also runs the active-only timers without focus
  (a terminal-launched app cannot take focus), to measure the poll's CPU.

## Local server with demo data

```bash
pnpm dev                                                   # repo root
pnpm --filter @gitwork/db exec tsx scripts/seed-demo.ts "$PWD/apps/web/.data/gitwork.sqlite" <workspaceId> 2000
```

The seed refuses non-local database URLs. Sign in with `EMAIL_TRANSPORT=outbox`: the code is in the
outbox file, and the verify link in it opens the app through `gitwork://sign-in`.

## Codebase map

```
Sources/GitworkCore   Foundation only. Models, APIClient, BoardStore (port of board-store.ts),
                      CacheStore, Keychain, DocText + Frontmatter (byte-exact port), DocSaver, Keymap
  Generated/          KeymapData.swift, written by export-keymap.mjs. Never edit by hand.
Sources/GitworkApp    AppKit: AppDelegate, AppModel (session), windows, sidebar, list, kanban, task
                      panel, DocTextView + MarkdownStyler + DocEditorViewController, command palette
Tests/                Swift Testing. Round-trip fixtures load from packages/core/fixtures/docs/.
Resources/            Info.plist (URL scheme `gitwork`), entitlements
scripts/bundle.sh     Builds, assembles, strips and signs the .app
```

## Rules

- Text offsets are UTF-16 (`NSString`/`NSRange`). Never use `String.count` or `Character` indexes on
  doc text: `\r\n` is one `Character`.
- The editor must leave untouched bytes identical. The fixture suite runs at the string level and
  through `DocTextView`; never weaken either.
- No timers while the app is inactive. Anything periodic starts in `appBecameActive`.
- No third-party packages without the owner's yes (Sparkle is pending).
- Every server call goes through `APIClient`; the server does the permission checks.
