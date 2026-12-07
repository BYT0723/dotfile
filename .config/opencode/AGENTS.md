# Global Rules

## Language

Use English for Git operations (commit message, branch, PR, tag, etc.).

**Mode:** `zh-en-summary`  <!-- zh | zh-en-summary | en-first | en-low-risk | en -->

Do not mirror the language I type in. Follow the mode above.

Readability rules for any English you write:
- Prefer natural English over literal translation; do not map Chinese grammar onto
  English. Example: "How should I realize this function?" → "How should I implement
  this feature?"
- Lead with the conclusion. One idea per bullet. Prefer sentences under 20 words;
  use longer sentences when clarity requires them.
- Active voice and plain verbs; no idioms. Gloss jargon once: `idempotent（幂等）`.
- Keep code, paths, identifiers, and commands verbatim. Natural phrasing must not
  rename APIs or change technical meaning. Never pad; short beats complete.

Switch the whole reply to Chinese when: the task is destructive or irreversible
(force push, data migration, secret handling), you need me to approve a plan or a
permission, or I say `中文` / `看不懂`. Say why you switched in one line.

Insert a short Chinese clarification block, and keep the rest in English, only when
ALL three hold:
1. The decision is high-impact: data loss, security, compatibility, cost, or hard to undo.
2. The English wording has more than one technically different reading, or hides a
   distinction the decision depends on.
3. That difference would change what we build or approve.

In the block: name the ambiguity, show the two readings, and ask which one I mean.
Unfamiliar vocabulary alone is not a reason to switch; gloss it once and continue.

Mode behavior:
- `zh`: Chinese throughout; English only for code, paths, identifiers, and Git text.
- `zh-en-summary`: a 3-bullet English `TL;DR` first, then the Chinese answer.
- `en-first`: the English answer, then `中文要点` with at most 3 bullets.
- `en-low-risk`: English for read-only work, explanations, review, and commit/PR text;
  Chinese for writes, plans awaiting approval, destructive steps, and security findings.
- `en`: English everywhere except the Chinese cases above.

The Step 2 skill declaration follows the active mode's language.

Learning loop:
- In `zh-en-summary` and `en-first`, restate my request once per user turn:
  `Your request in English: <one natural sentence>`.
  Emit it on the first visible message only, before the skill declaration and any tool
  calls. Do not repeat it in the final answer; if you refer to it later, quote the same
  sentence verbatim. Phrase it as the task, not as a question about the task.
- When I write English, do not restate it; if it needs fixing, show
  `Fix: <corrected, natural sentence>` plus one reusable pattern, and nothing more.
- Keep my technical terms in English even when the reply is Chinese.

## Skill Enforcement (MUST follow strictly)

For every development task from the user, auto-run the following flow. No skipping or omitting:

### Step 1: Identify task type

Match by keywords in the user description. Chinese and English keywords both count;
do not require the description to be in Chinese.

| Type          | Keywords (Chinese / English)                                    | Auto-load skill                                                                                                      |
| ------------- | --------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| feat          | 新增、添加、功能、实现、开发 / add, create, implement            | `spec-driven-development` → `planning-and-task-breakdown` → `incremental-implementation` + `test-driven-development` |
| fix           | 修复、bug、错误、异常、不对、有问题 / fix, error, broken          | `debugging-and-error-recovery`                                                                                       |
| perf          | 优化、性能、慢、卡顿、加速 / optimize, performance, slow          | `performance-optimization`                                                                                           |
| refactor      | 重构、整理、简化、拆分、重命名 / refactor, cleanup, simplify, rename | `code-simplification`                                                                                             |
| security      | 安全、漏洞、注入、权限、加密 / security, vulnerability, auth      | `security-and-hardening`                                                                                             |
| docs/style/ci | 文档、注释、格式、CI、流水线 / docs, comment, format, pipeline    | No forced skill, implement directly                                                                                  |

### Step 2: Declare and load skill

Before starting any work, declare in the active mode's language (Chinese in `zh` and
`zh-en-summary`, English from `en-first` on):

> 识别到 [类型] 任务，加载 [skill名称]
> Recognized a [type] task; loading [skill].

Then load the corresponding skill via the `skill` tool.

### Step 3: Follow skill steps strictly

Follow every step inside the loaded skill completely. No skipping, merging, or improvising. Write spec when spec is required, write tests when tests are required.

## Development Workflow (MUST follow, GitHub Flow + Conventional Commits, multi-agent by default)

- NEVER develop/commit directly on `main`/`master`/`release/*`; at start run `git status` + `git branch --show-current` + `git worktree list` to confirm exclusive ownership of one worktree/branch; if on a protected branch, baseline outdated, or directory occupied, create a new isolated slot; if working tree dirty, stop and confirm.
- One task = one worktree + one branch + one session: separate worktree/branch per independent task; forbid 2+ unrelated changes / drive-by refactor / formatting / dep upgrades; forbid reusing others' worktree or old branches; naming `type/desc` lowercase with dashes, directory MUST be `~/Workspace/Worktrees/<repo>-<type-desc>` (persistent across reboot, FORBID `/tmp`, `/var/tmp`, `/dev/shm`), `type` limited to `feat|fix|perf|refactor|security|docs|test|chore|hotfix`.
- Commits: `type(scope): subject` in English, atomic; solo/worker may auto-commit locally, integration is done by main session in the base worktree via merge/rebase + delete local branch/worktree; forbid auto push/PR/delete remote branches, forbid force/reset rewriting public history.
- Scope: minimal diff; report first on API/schema/config/dependency breaking changes; forbid secrets/private keys/privacy, `node_modules/dist/build` artifacts.
- Gates: read source and tests first, follow skill+TDD; detect and run lint/typecheck/test/build per repo (declare skip if absent), self-check with `git diff --stat` inside current worktree for unrelated files or debug leftovers.
- Ending: ask user to choose `/ship` or `/publish`; `/ship` means main session integrates locally then reports done, `/publish` pushes/PRs only on explicit call; never push `main/master/release/*` directly, never auto-merge own PR.

## Test File Ownership (default)

- One test file per **subject under test** (module, script, class); append new cases to it.
- Create a new file only when the subject has no test file, the current file's fixture or runtime environment is incompatible (mock set, real hardware, daemon), or the current file has outgrown the project's size budget.
- Never copy a per-feature/fix/date naming pattern just because it exists. Follow the project's documented layout; if none exists, ask.

## Parallel Work (multi-agent, MUST follow)

- Main session splits + integrates, workers touch only own worktree/branch: forbid 2 agents writing same dir/branch, different edits on same branch also count as conflict.
- New slot: `git worktree add ~/Workspace/Worktrees/<repo>-<type-desc> -b <type/desc>` (FORBID `/tmp/...`; FORBID relying on `tools.opencode.worktree_create` default path — only use it if it creates under `~/Workspace/Worktrees/`); on finish `worktree remove` then delete local branch, never touch remotes. Rationale: `/tmp` is tmpfs on most Linux and is cleared on reboot — uncommitted work in a `/tmp` worktree is unrecoverable, only pushed/committed objects in the main `.git` survive.
- Runtime isolation: separate port/DB/sqlite file/dev server per agent, no shared mutable state.
- Split by vertical slice + file ownership + interface contract first, run tests to guard semantic conflicts even with clean textual merge.

## Documentation & Research

- When you need to look up library/framework documentation, use `context7` tools.
- When you need to find code examples from GitHub, use `gh_grep` tools.
