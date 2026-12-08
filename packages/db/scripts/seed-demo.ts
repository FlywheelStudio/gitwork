/**
 * Seeds a local dev database with a demo board (2,000 tasks) and a docs repo, for trying the Mac
 * app and measuring it without GitHub. Writes cache rows only, as the E2E suites do. Local files
 * only: never point it at a shared database.
 *
 *   pnpm --filter @gitwork/db exec tsx scripts/seed-demo.ts <sqlite file> <workspace id> [tasks]
 */
import { ghDocBlobs, ghDocFiles, ghDocRoots, ghIssues, ghProjectFields, ghProjectItems, ghProjects, ghRepos, workspaceGithub, workspaceRepos } from "../src/index";
import { openSqlite } from "../src/node";

const [file, workspaceId, count] = process.argv.slice(2);
if (!file || !workspaceId) {
  console.error("usage: seed-demo.ts <sqlite file> <workspace id> [tasks]");
  process.exit(1);
}
if (!/^(file:)?[./~\w-]/.test(file) || /^(libsql|https?|wss?):/.test(file)) {
  console.error("seed-demo writes local SQLite files only.");
  process.exit(1);
}
const TASKS = Number(count ?? 2000);

const README = `---
title: Demo handbook
owner: Platform team
status: draft
---
# Demo handbook

Seeded by \`packages/db/scripts/seed-demo.ts\`. Edit this doc in the Mac app.

## Sections

- **Setup**: see docs/guide/setup.md
- *Process*: how work moves across the board
- \`code\` spans and [links](https://example.com)

\`\`\`swift
let fast = true
\`\`\`

> A quote, for the styling.
`;
const SETUP = "# Setup\r\n\r\nThis file uses CRLF line endings.\r\nThe editor must keep them.\r\n";

const { db } = openSqlite(file.startsWith("file:") ? file : `file:${file}`);
const now = new Date();
const at = new Date("2026-05-01T00:00:00Z");
const options = [
  { id: "s-todo", name: "Todo", color: "GRAY" },
  { id: "s-doing", name: "In progress", color: "YELLOW" },
  { id: "s-review", name: "In review", color: "BLUE" },
  { id: "s-done", name: "Done", color: "GREEN" },
];
const root = "R_demo_docs:main:";
await db.batch([
  db.insert(ghRepos).values({ nodeId: "R_demo", githubId: 9001, installationId: 900, owner: "demo", name: "app", fullName: "demo/app", private: true, htmlUrl: "https://github.com/demo/app", syncedAt: now }),
  db.insert(ghRepos).values({ nodeId: "R_demo_docs", githubId: 9002, installationId: 900, owner: "demo", name: "handbook", fullName: "demo/handbook", private: true, defaultBranch: "main", htmlUrl: "https://github.com/demo/handbook", syncedAt: now }),
  db.insert(ghProjects).values({ nodeId: "PVT_demo", installationId: 900, ownerLogin: "demo", number: 1, title: "Demo board", url: "https://github.com/orgs/demo/projects/1", syncedAt: now }),
  db.insert(ghProjectFields).values([
    { nodeId: "F_status", projectNodeId: "PVT_demo", name: "Status", dataType: "SINGLE_SELECT", config: options, syncedAt: now },
    { nodeId: "F_start", projectNodeId: "PVT_demo", name: "Start date", dataType: "DATE", config: null, syncedAt: now },
    { nodeId: "F_target", projectNodeId: "PVT_demo", name: "Target date", dataType: "DATE", config: null, syncedAt: now },
  ]),
  db.insert(workspaceGithub).values({ workspaceId, installationId: 900, projectNodeId: "PVT_demo", linkedAt: now }),
  db.insert(workspaceRepos).values([
    { workspaceId, repoNodeId: "R_demo" },
    { workspaceId, repoNodeId: "R_demo_docs", docsPath: "" },
  ]),
  db.insert(ghDocRoots).values({ id: root, repoNodeId: "R_demo_docs", branch: "main", path: "", headOid: "c0ffee", treeOid: "7ree", syncedAt: now }),
  db.insert(ghDocFiles).values([
    { rootId: root, path: "README.md", blobSha: "a".repeat(40), size: README.length },
    { rootId: root, path: "docs/guide/setup.md", blobSha: "c".repeat(40), size: SETUP.length },
  ]),
  db.insert(ghDocBlobs).values([
    { sha: "a".repeat(40), text: README, size: README.length, fetchedAt: now },
    { sha: "c".repeat(40), text: SETUP, size: SETUP.length, fetchedAt: now },
  ]),
]);

const words = ["Fix", "Add", "Refactor", "Document", "Speed up", "Test", "Remove", "Rename"];
const things = ["sign-in", "kanban drag", "doc editor", "sync poll", "webhook retry", "audit log", "invite email", "timeline"];
const day = (n: number) => new Date(Date.UTC(2026, 11, 1 + (n % 60))).toISOString().slice(0, 10);
for (let start = 1; start <= TASKS; start += 200) {
  const ns = Array.from({ length: Math.min(200, TASKS - start + 1) }, (_, i) => start + i);
  await db.batch([
    db.insert(ghIssues).values(
      ns.map((n) => ({
        nodeId: `I_demo${n}`,
        repoNodeId: "R_demo",
        number: n,
        title: `${words[n % words.length]} ${things[(n * 7) % things.length]} (${n})`,
        body: `Body of task ${n}.`,
        state: n % 11 === 0 ? "closed" : "open",
        labels: n % 5 === 0 ? [{ name: "bug", color: "d73a4a" }] : [],
        assignees: [],
        htmlUrl: `https://github.com/demo/app/issues/${n}`,
        createdAtGh: at,
        githubUpdatedAt: at,
        syncedAt: now,
      })),
    ),
    db.insert(ghProjectItems).values(
      ns.map((n) => {
        const o = options[n % options.length]!;
        return {
          nodeId: `PVTI_demo${n}`,
          projectNodeId: "PVT_demo",
          contentType: "ISSUE",
          contentNodeId: `I_demo${n}`,
          fieldValues: {
            F_status: { type: "single_select", optionId: o.id, name: o.name },
            F_start: { type: "date", date: day(n) },
            F_target: { type: "date", date: day(n + 3) },
          } as never,
          githubUpdatedAt: at,
          syncedAt: now,
        };
      }),
    ),
  ]);
}
console.log(`seeded ${TASKS} tasks and 2 docs into workspace ${workspaceId}`);
