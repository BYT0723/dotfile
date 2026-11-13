---
description: Solo本地收尾: review+simplify+squash合基线, 不访问remote
---

本地收尾命令。只操作本地 Git 数据；禁止 `push`、建 PR、`fetch`、`pull`、访问 remote、`--force` 或用 `reset` 改写历史。需要上云时由用户显式调用 `/publish`。

按需加载 `code-review-and-quality`、`code-simplification` 和 `git-workflow-and-versioning`，范围仅限本次 diff。

1. **Preflight**：依次执行 `git status --short`、`git branch --show-current`、`git worktree list`。解析本地 base：存在 `main` 则用 `main`，否则用 `master`；两者都不存在则 STOP。记录当前 `<base-before>`（`git rev-parse <base>`），定位检出 base 的 worktree 并确认其工作区干净；当前 worktree 若检出 feature，也必须干净。不得为了清理而删除用户文件；发现 `.env`、密钥或证书等疑似敏感文件时 STOP 并报告路径。
2. **定界**：确定目标 `<feature>`（优先使用 `$ARGUMENTS`；未提供时，当前分支是非 base 分支才可推断，否则 STOP 要求指定）。确认它是本地分支、不是 base 或 `release/*`，且尚未合入 base。检查 `git diff --stat <base>...<feature>`、`git log --oneline <base>..<feature>`；若 feature 在其他 worktree 检出，也检查该 worktree 状态，脏则 STOP。发现超出本次任务的改动则 STOP，不顺手处理。
3. **Review + Simplify**：仅审查本次 diff，先检查正确性，再检查可读性；按 Critical / Required / Nit 分级，只修 Critical 和 Required，Nit 保留并在结果中说明。修复只能落在 feature 分支及其改动文件；不得改测试来迎合实现。若需修复但没有可安全操作的 feature worktree，或测试意图不清，STOP 请用户先处理。每轮修改后运行项目实际存在的 lint / typecheck / test / build gates；缺失项注明 skip。通过后将修复提交到 feature 分支，提交信息用英文 Conventional Commit（`type(scope): subject`），并确认 feature worktree 干净。完成审查/修复后记录 `<feature-before>`（`git rev-parse <feature>`），不得加入 `node_modules`、`dist`、`build` 等产物。
4. **Squash 到本地 base**：merge 前再次确认 base worktree 干净，且 `git rev-parse <base>` 仍等于 `<base-before>`、`git rev-parse <feature>` 仍等于 `<feature-before>`。任一提交快照变化或工作区变脏，STOP，重新审查并运行 gates，不要沿用旧结论。校验通过后执行 `git merge --squash <feature>`。有冲突、意外文件或结果不符合预期时 STOP，保留现场并等待用户处理；禁止自行 reset/丢弃改动。合并后检查 diff 和状态，运行全部适用 gates；提交前再次确认 base/feature 快照未变化、没有未暂存或未跟踪改动，且暂存 diff 与 gates 开始前一致。任一检查失败则 STOP，不提交。全部通过后创建一个英文 Conventional Commit（`type(scope): subject`），将本次改动作为一个原子提交。
5. **清理与核验**：确认提交成功且工作区干净后再处理 feature worktree；仅当路径明确属于本次任务、不是当前工作目录且工作区干净时才移除，否则保留并报告。Squash commit 不会让 feature 原有提交成为 base 的祖先，因此 `git branch -d <feature>` 通常会拒绝删除；不得改用 `-D`，安全起见保留并报告该分支。执行 `git diff --stat <base-before>..HEAD` 和 `git status --short`，确认无额外改动。禁止运行 `fetch -p` 或其他 remote 操作。
6. **上报并停止**：汇报 `CHANGES`（本地提交及内容）、`DIDN'T TOUCH`（保留的 Nit）、`VERIFICATION`（各 gate 通过或 skip）和清理结果。需要上云时提醒用户显式调用 `/publish`。
