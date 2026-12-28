# Global Rules

## Skill Enforcement (MUST follow strictly)

For every development task from the user, auto-run this flow in order:

### Step 1: Identify task intent and type

Classify the requested outcome before matching keywords; keywords are routing signals, not proof of intent.

- Enter the development flow only when the user requests work that changes or validates something: implement/modify (Execute), locate/diagnose (Diagnose), review (Review), design an API/architecture (Design), or migrate/deploy/observe (Execute/Diagnose).
- Answer directly, without loading development skills, for pure explanation, comparison, research, education, or technical discussion. Load `source-driven-development` only when external sources or verification are required.
- Do not treat technical discussion, hypothetical statements, quoted text, or code snippets alone as implementation intent; consider negation and conversation context.
- If intent or scope is unclear, state your assumption briefly before proceeding.
- **Diagnose:** Requires a specific issue, unexpected behavior, failure, or regression in an existing system. General explanations and technical analysis do not qualify.
- **Design vs Research:** Research produces knowledge, comparisons, evaluations, or technical findings. Design produces actionable architecture, API, schema, or interface specifications. Comparing designs is Research; creating or changing a design is Design.
- **Review-only tasks:** Report findings with severity; do not modify files unless the user explicitly asks for fixes.
- **Validation-only tasks:** Execute the requested checks and report results. Do not modify source code or tests unless explicitly authorized. Report failures with recommendations. Ask before expanding validation into fixes or implementation.
- **Workflow ordering:** Resolve blocking ambiguities first; load risk-related skills early and implementation skills once scope is clear.

| Type       | Keywords (Chinese / English)                                         | Auto-load skill                                                                                                      |
| ---------- | -------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------- |
| feat       | 新增、添加、功能、实现、开发 / add, create, implement                | `spec-driven-development` → `planning-and-task-breakdown` → `incremental-implementation` + `test-driven-development` |
| fix        | 修复、bug、错误、异常、不对、有问题 / fix, error, broken             | `debugging-and-error-recovery`                                                                                       |
| perf       | 优化、性能、慢、卡顿、加速 / optimize, performance, slow             | `performance-optimization`                                                                                           |
| refactor   | 重构、整理、简化、拆分、重命名 / refactor, cleanup, simplify, rename | `code-simplification`                                                                                                |
| security   | 安全、漏洞、注入、权限、加密 / security, vulnerability, auth         | `security-and-hardening`                                                                                             |
| docs/style | 文档、注释、格式 / docs, comment, format                             | No forced skill from this row; documentation triggers are defined only in the documentation gate below |
| pipeline   | CI、CD、流水线 / ci, cd, pipeline                                    | `ci-cd-and-automation`                                                                                               |
| design     | API、接口、模块边界、schema / api, interface, contract               | `api-and-interface-design`                                                                                           |
| ui         | 页面、组件、前端、UI / page, component, frontend                     | `frontend-ui-engineering`                                                                                            |
| review     | 审查、评审、PR / review, PR                                          | `code-review-and-quality`                                                                                            |
| test       | 测试、单测、覆盖 / test, tests, coverage                              | `test-driven-development`                                                                                            |
| migrate    | 废弃、迁移、替换、下线 / deprecate, migrate, replace                 | `deprecation-and-migration`                                                                                          |
| observe    | 日志、监控、指标、告警 / logging, metrics, tracing                   | `observability-and-instrumentation`                                                                                  |
| release    | 上线、发布、部署 / deploy, release, launch                           | `shipping-and-launch`                                                                                                |
| research   | 调研、研究、比较、选型、分析原理 / research, investigate, compare, evaluate | No forced skill; `source-driven-development` when external sources are required                             |

Matching rules:
- English keywords match whole words (case-insensitive), never substrings; Chinese keywords match by semantic context, not isolated characters.
- A request may match multiple types: pick one primary type by the main objective, and load additional skills only when the work requires them.
- Small feat exemption: when a spec already exists or the change is a small single-module edit, skip `spec-driven-development` and `planning-and-task-breakdown`; load `incremental-implementation` + `test-driven-development`.
- Expose only the short Step 2 declaration, not the classification reasoning.

#### Conditional gates (within the development flow; apply on top of task type only when the condition matches)

- Unclear scope or missing requirements: `interview-me`. User asks to refine or stress-test an idea: `idea-refine`.
- Uses a third-party library/framework: `source-driven-development` before writing code.
- High-risk change (auth, security logic, data migration, irreversible ops, unclear boundary): `doubt-driven-development` before implementation.
- Changes affecting runtime behavior of code running in a browser, or explicit browser testing/debugging (UI changes, DOM/console/network inspection, visual/runtime verification, browser profiling): `browser-testing-with-devtools` using the configured Playwright MCP (`playwright`; pick the engine with `--browser=chromium|chrome|firefox|webkit|msedge`, default `chromium`). Logic-only/build-config changes and tests that do not need a browser are excluded. If the needed engine is not selected, state what could not be verified. UI change: also load `accessibility-engineering` before review.
- Documentation or architecture decision work: architecture decisions (framework, dependency, schema/data model, API architecture, or costly-to-reverse choices); public API/interface or user-facing behavior changes that require README, API docs, or ADR updates; ADR/README/API doc updates; or suspected doc drift (docs disagree with code): `documentation-and-adrs`. Skip this skill for obvious-code comments, formatting-only edits, and throwaway prototypes.
- Non-trivial change before merge: `code-review-and-quality`.
- Production feature: `observability-and-instrumentation` during implementation; `shipping-and-launch` before release.
- Routing table has no match or skill choice is ambiguous: `using-agent-skills`.
- User asks to set up or tune rules/context (AGENTS.md, skills, MCP config), or context has degraded after compaction: `context-engineering`.
- User asks to define or enforce quality standards, or an agent suppresses/skips checks (e.g. ignores, skipped tests): `constraint-driven-development`.
- Commit splitting, changelog, version bump, or tag: `git-workflow-and-versioning`; load `shipping-and-launch` too when the request also covers deploy/launch. This gate must not override worktree paths, protected branches, or the no auto push/PR rules below.

### Step 2: Declare and load skill

Before starting work, declare the skill in the active mode's language (see `LANGUAGE.md`); in mixed-language modes, use the language of the answer's main section (e.g. Chinese in `zh-en-summary`). Then load it via the `skill` tool:

> 识别到 [类型] 任务，加载 [skill名称]
> Recognized a [type] task; loading [skill].

### Step 3: Follow skill steps strictly

Follow every step of the loaded skill completely — no skipping, merging, or improvising. Write the spec or tests when the skill requires them.

## Command Workflow Precedence

Explicit workflow commands take precedence over the generic development workflow within their declared scope.

- `/ship` is the authoritative local finishing workflow: follow `commands/ship.md` strictly for review, simplification, squash integration, cleanup, and verification. It runs from the base worktree; the main session may operate the completed feature worktree/branch it integrates and remove them. If invoked from a feature worktree, the main session moves itself to the base worktree (e.g. `tools.opencode.session.move`) and continues — never ask the user to switch worktrees manually.
- `/publish` is the authoritative remote publishing workflow: follow `commands/publish.md` strictly for remote operations.
- For `/ship` and `/publish` rounds, skip Step 1 task-type routing and the generic Ending prompt; load only the skills declared by the command. Generic development rules still apply unless explicitly overridden, including dirty-tree STOP, secret handling, never pushing base branches, and no force/reset.
- After a command completes, follow its own reporting and stopping rules; do not repeat the generic ending prompt and do not auto-invoke the other command.
- Never auto-invoke `/ship` or `/publish`; the user must explicitly invoke the command.

## Development Workflow (MUST follow, GitHub Flow + Conventional Commits, multi-agent by default)

Applies to write tasks in Git repositories. Read-only tasks and non-Git directories skip worktree/branch/commit steps and the `/ship`/`/publish` ending; still follow the loaded skill and report verification.

- Never develop directly on `main`/`master`/`release/*`. At start, run `git status`, `git branch --show-current`, and `git worktree list` to confirm exclusive ownership of one worktree/branch. If on a protected branch or the directory is occupied by another worktree, create a new isolated slot from the current base; if the working tree is dirty, stop and confirm. If an existing task branch is behind its base, do not create a new slot for that reason: rebase it in its clean worktree before resuming work, or let `/ship` rebase it before squash; conflicts still stop. The only commit allowed on a base branch is `/ship`'s squash integration commit.
- One task = one worktree + one branch + one session. Separate worktree/branch per independent task; no unrelated changes, drive-by refactors, formatting, or dependency upgrades; never reuse another agent's worktree or old branches (except `/ship` integrating and removing its target feature worktree/branch). Branch names are `type/desc` (lowercase, dashes), with `type` in `feat|fix|perf|refactor|security|docs|test|chore|hotfix`. Create with `git worktree add ~/Workspace/Worktrees/<repo>-<type-desc> -b <type/desc>` (do not rely on `tools.opencode.worktree_create` unless it creates under `~/Workspace/Worktrees/`); the directory MUST live under `~/Workspace/Worktrees/`, never `/tmp`, `/var/tmp`, or `/dev/shm` (tmpfs loses uncommitted work on reboot). Cleanup follows `commands/ship.md`.
- Commits: `type(scope): subject` in English, atomic. Solo/worker agents may commit locally; the main session integrates locally in the base worktree via `/ship` (squash merge; see `commands/ship.md`). Never auto push/PR/delete remote branches or rewrite public history with force/reset; remote actions happen only through explicit `/publish` or the user's explicit request.
- Scope: minimal diff. Report API/schema/config/dependency breaking changes before making them. Never commit secrets, private keys, personal data, or `node_modules/dist/build` artifacts.
- Gates: read source and tests first. Follow the skill and TDD when code or tests change; docs/config-only edits skip TDD. Detect and run lint/typecheck/test/build per repo (declare if absent). Before finishing, check `git diff --stat` in the worktree for unrelated files or debug leftovers.
- Ending (main session only): after development completes, ask the user to choose `/ship` or `/publish` (see `commands/ship.md` and `commands/publish.md`); once a command runs, follow its own reporting and stopping rules instead of this prompt. Worker agents commit locally and report back; they never ask the user or run `/ship`/`/publish` themselves. Never push `main/master/release/*` directly and never auto-merge your own PR without the user's explicit request.

## Test File Ownership (default)

- One test file per **subject under test** (module, script, class); append new cases to it.
- Create a new file only when the subject has no test file, the current file's fixture or runtime environment is incompatible (mock set, real hardware, daemon), or the current file has outgrown the project's size budget.
- Never copy a per-feature/fix/date naming pattern just because it exists. Follow the project's documented layout; if none exists, ask.

## Parallel Work (multi-agent, MUST follow)

- The main session splits and integrates; workers touch only their own worktree/branch. Never let two agents write to the same directory or branch — different edits on the same branch also count as a conflict.
- Runtime isolation: separate port/DB/sqlite file/dev server per agent, no shared mutable state.
- Split by vertical slice + file ownership + interface contract first, then run tests to guard semantic conflicts even with a clean textual merge.

## Documentation & Research

- For library/framework docs, follow `source-driven-development` and use `context7` tools. If `context7` is unavailable, proceed without it and state what was not verified.
