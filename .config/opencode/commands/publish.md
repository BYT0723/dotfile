---
description: Solo上云(仅显式调用): push特性分支并创建PR, 不直推base
---

仅用户显式调用 `/publish` 才执行。只推送特性分支并创建或查看 PR；绝不推送 `main`、`master`、`release/*`，绝不 force push（包括用户要求时）。除第 4 步经用户本次明确要求合并外，不自动合并、不删除远程分支，也绝不手动执行 `git push --delete`。

目标分支：`$ARGUMENTS` 为空则使用当前分支；非空则使用指定分支。目标必须是当前 worktree 已检出的分支，否则 STOP，避免在错误 worktree 上运行 gates 或推错代码。先用 `git rev-parse --verify refs/heads/<branch>` 确认本地分支存在。

1. **Preflight**：依次执行 `git status --short`、`git branch --show-current`、`git worktree list`。工作区不干净则 STOP，让用户自行提交或处理；不得代为混入提交。解析 base：本地 `main` 存在则用 `main`，否则用 `master`；都不存在则 STOP。目标若是 base 或 `release/*` 一律 STOP，不设直推例外。
2. **Scope + gates**：检查 `git diff --stat <base>...<branch>`、`git log --oneline <base>..<branch>` 和 `git status -sb`，确认只包含本次任务且分支领先 base；记录审核快照 `<branch-before>`（`git rev-parse refs/heads/<branch>`）。push 前运行项目实际存在的 lint / typecheck / test / build gates，任一失败则 STOP；缺失项注明 skip。不得为了通过 gates 修改代码或测试；如需修复，停止并要求先在 feature 分支修复、提交后重跑。
3. **Push（仅特性分支，幂等）**：gates 完成后再次确认工作区干净，且当前分支及其 HEAD 仍是 `<branch>` / `<branch-before>`；否则 STOP，重新检查 scope 并重跑 gates。若已有 upstream，确认它是 `origin/<branch>`；不是则 STOP。将审核过的 `<branch-before>` 明确推送到 `refs/heads/<branch>`（无 upstream 时推送成功后再设置 tracking）；禁止 force push。若 push 因远端更新而被拒，检查 `git status -sb`，STOP 并要求重新同步、审核和验证，不能强推。其他失败时检查 `gh pr view`；判断不清则 STOP，不重建或改写远端分支。
4. **PR（幂等）**：先运行 `gh pr view <branch>`；已有 PR 则返回其 URL，否则执行 `gh pr create --base <base> --fill`，并确认描述包含 what / why / verification / risk。若创建因并发而失败，重新运行 `gh pr view <branch>`；只有找到指向预期 base 且内容匹配的 PR 才视为成功，否则 STOP 并报告。只创建/查看 PR，不自动合并。即使 CI 通过，也只有用户在本次明确要求合并时才能运行 `gh pr merge --squash --delete-branch --auto`；此显式请求允许 GitHub 在合并后删除该 feature 远程分支，禁止未授权合并/删除，也禁止手动 `git push --delete`。
5. **上报并停止**：汇报 pushed branch、PR URL、`gh pr checks` 状态及 gates 结果。本命令只负责远端操作，不执行本地同步、worktree/branch 清理，也不调用 `/ship`；PR 合并后的本地 base 同步与清理由用户另行处理。上报后停止，不触发通用 `/ship`/`/publish` 询问。
