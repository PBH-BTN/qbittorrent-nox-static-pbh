---
name: shield-patch-workflow
description: 在 ShieldEdition 修改 qBittorrent 后端或 WebUI 源码、整理已有补丁、同步上游版本、处理 git am 冲突或维护 shield.bash 的检出与导出流程时使用。
---

# ShieldEdition 补丁开发

先读仓库根目录的 `MEMORY.md` 和 [SHIELD.md 的补丁开发章节](../../../SHIELD.md#补丁开发)。外层仓库交付补丁，内层 Git 工作区开发源码。以下命令从外层执行，使用 `git -C` 明确操作对象。

## 确认现场

```bash
git status --short
head -n 1 shield-versions
./shield.bash status
```

按用户指定版本设置 `ver`，未指定时用 `ver="$(head -n 1 shield-versions)"`。只检查补丁时直接运行 `./shield.bash check-patches`，无需检出开发工作区。

```bash
./shield.bash checkout "$ver"
wt="qbittorrent-${ver}"
git -C "$wt" status --short --branch
git -C "$wt" log --reverse --oneline "shield-base-${ver}..HEAD"
```

`checkout` 复用已有工作区，不等于同步。核对提交和外层当前补丁，特别是拉取更新或切换版本后。需要重放时，仅在工作区干净且提交均已导出后运行 `./shield.bash apply "$ver"`。发现已有修改、未导出提交或外层补丁分歧时，先分清归属；无法安全合并时询问用户，不用重置或重新导出覆盖现场。

## 修改与导出

1. 在 `$wt` 内改源码、运行针对性验证。按功能暂存明确的文件，检查 `git -C "$wt" diff --cached`，再创建源码提交。修改已有补丁时，先确认目标提交，按 `SHIELD.md` 的 amend 或 fixup 流程整理。导出前确认提交线性、工作区干净。
2. 共享改动运行 `git -C "$wt" rebuild-patches`。它会重写整套补丁。仅在明确需要版本独立系列时加 `--target "$ver"`，并核对 `.complete-series`。若共享导出被版本覆盖阻止，先确认目标，不要为绕过限制改成版本专用。
3. 运行 `./shield.bash check-patches`，再用 `git status --short -- patches/shield` 和 `git diff --stat -- patches/shield` 核对新增、删除、重编号和无关变化。单独查看未跟踪的新补丁。报告导出目标、变动的补丁和各版本验证结果。补丁能应用不等于功能已验证。仅在用户要求时提交外层仓库。

## 冲突与工作流回归

- `git am` 中断：按报错给出的工作区路径处理，首次检出失败时入口链接可能还未创建。用 `git am --show-current-patch` 查看当前补丁，解决并暂存冲突文件后 `git am --continue`，直到剩余补丁全部应用。核对末尾提交后再导出。
- 修改检出或导出脚本：运行 `bash tests/patch-workflow.bash` 和 `shellcheck -x shield.bash tests/patch-workflow.bash`。重点核对链接根目录与源码子目录导出、冲突续接、重放前后 Git 树一致。用隔离夹具测试重放，保留开发者的实际工作区。
