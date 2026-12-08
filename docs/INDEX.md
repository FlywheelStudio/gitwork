# Docs Index

| Doc | Description |
|---|---|
| [STATE.md](STATE.md) | Status board: in progress, completed, backlog. |
| [spec.md](spec.md) | v1 product spec: glossary, roles, write path, architecture, build phases, risks. |
| [roadmap.md](roadmap.md) | Plan: self-host release, Linear-class speed, keyboard, UI, parity matrix. Accepted 2026-11-10. |
| [design.md](design.md) | Design system: Liquid Glass by default, per-user styles, themes, density; tokens; app icon. |

## Decisions

| # | Record |
|---|---|
| 001 | [Open source under AGPL-3.0; self-host anywhere](decisions/001-open-source-agpl.md) |
| 002 | [Standard Next.js with OpenNext, not vinext](decisions/002-nextjs-opennext.md) |
| 003 | [SQLite through Drizzle (D1 / SQLite file)](decisions/003-sqlite-drizzle.md) |
| 004 | [Platform services behind adapters](decisions/004-platform-adapters.md) |
| 005 | [Better Auth, magic link first, invite-only](decisions/005-auth-magic-link.md) |
| 006 | [Account → Workspace → board + repos; org-owned only](decisions/006-domain-model.md) |
| 007 | [Four fixed roles; the app role is the authority](decisions/007-roles.md) |
| 008 | [Write attribution and the audit log](decisions/008-write-attribution.md) |
| 009 | [Tasks from Projects v2; field mapping](decisions/009-tasks-projects-v2.md) |
| 010 | [Webhook cache with 15-minute reconcile](decisions/010-sync-cache.md) |
| 011 | [Docs editing model](decisions/011-docs-editing.md) |
| 012 | [Hidden items for Read Only users](decisions/012-visibility-filter.md) |
| 013 | [Native Mac app](decisions/013-native-mac-app.md) |
| 014 | [Notifications without email in v1](decisions/014-notifications.md) |
| 015 | [pnpm monorepo, versioned REST API, working name](decisions/015-monorepo-api.md) |
| 016 | [libsql on Node, batch-only atomic writes, build-time driver split](decisions/016-db-driver-and-atomic-writes.md) |
| 017 | [Identity: Better Auth for identity only; GitHub gate; sign-up policy](decisions/017-identity.md) |
| 018 | [Everyone in a workspace sees all members' names and emails](decisions/018-member-list-visibility.md) |
| 019 | [Instance admins and email from the environment; wizard creates the GitHub App](decisions/019-instance-setup.md) |
| 020 | [Linking a workspace is checked with the user's own GitHub token](decisions/020-workspace-link-boundary.md) |
| 021 | [Task writes: user token first, App on refusal, synchronous](decisions/021-task-writes.md) |
| 022 | [Cloudflare hosting requires the Workers Paid plan](decisions/022-cloudflare-paid-plan.md) |
| 023 | [Self-host release scope](decisions/023-self-host-release.md) |
| 024 | [AGPL-3.0-only confirmed; contributions under a DCO](decisions/024-license-dco.md) |
| 025 | [Self-host v0.1 ships with tasks only, before docs](decisions/025-release-order.md) |
| 026 | [Client store with polled deltas](decisions/026-client-store-sync.md) |
| 027 | [Optimistic edits; bulk edits through the job queue](decisions/027-optimistic-edits.md) |
| 028 | [One keymap; Linear's default keys](decisions/028-keymap.md) |
| 029 | [A Linear project is a board field plus a doc](decisions/029-projects.md) |
| 030 | [Assignees are GitHub users only](decisions/030-assignees.md) |
| 031 | [Linear features out of scope for v1](decisions/031-v1-scope.md) |
| 032 | [Triage is linked-repo issues not on the board](decisions/032-triage.md) |
| 033 | [Sync by snapshot ETag, not a change table; no IndexedDB yet](decisions/033-snapshot-etag-sync.md) |
| 035 | [Docs cache: tree by folder oid, text by blob sha](decisions/035-docs-cache.md) |
| 036 | [Doc writes: one signed commit, conflict check, pull request fallback](decisions/036-doc-writes.md) |
| 037 | ["Rich text" is a live preview over the source, not WYSIWYG](decisions/037-rich-text-view.md) |
| 038 | [Docs show each repo's whole tree, loaded automatically](decisions/038-whole-repo-tree.md) |
| 040 | [Mac app v1: one SwiftPM package, code sign-in, poll only while active](decisions/040-mac-app-v1.md) |
| 041 | [Mac app updates through Sparkle, checked on activation](decisions/041-mac-updates-sparkle.md) |
| 042 | [Liquid Glass by default; styles and themes per user](decisions/042-liquid-glass-user-styles.md) |
| 043 | [The Mac app requires macOS 26](decisions/043-mac-minimum-macos-26.md) |

## Features

| Doc | Description |
|---|---|
| [features/scaffold.md](features/scaffold.md) | Monorepo, D1 + libsql behind one `Db` type, build-time driver split, tests, CI. |
| [features/identity.md](features/identity.md) | Email-code sign-in, accounts, workspaces, roles, invites, GitHub link, `/api/v1`. |
| [features/github-app.md](features/github-app.md) | Setup wizard, GitHub App, installations, webhooks, cache, reconcile. |
| [features/tasks.md](features/tasks.md) | Board and repo link, list / kanban / timeline, task edits, visibility filter, audit log. |
| [features/self-host.md](features/self-host.md) | Docker image, config check, /setup/health, backup, release pipeline, DCO. |
| [self-host/README.md](self-host/README.md) | Self-host guide: Docker, Cloudflare, upgrades, backups, troubleshooting. |
| [features/speed.md](features/speed.md) | Client store, /sync with ETag, optimistic edits, side panel, measured budgets. |
| [features/keyboard.md](features/keyboard.md) | Shared keymap, command menu, pickers, bulk edit with undo, shortcut sheet. |
| [features/shell.md](features/shell.md) | Workspace layout and sidebar, grouped virtualized list, dense cards, write-path line, dark mode. |
| [features/docs.md](features/docs.md) | Repo trees (whole repo by default), rich-text editor, frontmatter panel, images, commits, PR fallback, conflicts, presence. |
| [features/mac-app.md](features/mac-app.md) | Mac app: sign-in, list, kanban, TextKit 2 docs editor, offline cache and drafts, Sparkle updates, releases, measured speed. |
