# qBittorrent-ShieldEdition 技术规范

## 协作准则
- **不敷衍寒暄**：不使用“你说得对”“很好的建议”等空泛客套话，直接聚焦问题、方案与结果。
- **上下文同步**：始终先阅读 `MEMORY.md` 了解当前项目状态；**完成重要任务、架构调整或验证里程碑后，及时更新 `MEMORY.md`。**
- **代码优先**：严格围绕实际需求推进，仅实现明确要求的功能，不做无关重构或占位代码。
- **隐私与脱敏**：禁止在 `MEMORY.md`、规范文档或提交内容中写入密钥、Token、工作区外的本机绝对路径、私有地址或个人身份信息；需要占位时使用 `[OWNER]/[REPO]`。
- **格式约定**：所有文件的换行、缩进、编码与末尾空行严格遵循 `.editorconfig`（Markdown 使用 4 空格缩进、LF 换行、保留末尾换行、去除行尾空白）。

## 仓库目录约定
- **`specs/`**：ShieldEdition 的需求目标、协议规范与功能设计文档（独立于上游 `docs/` 网站源码）。
- **`SHIELD.md`**：ShieldEdition 补丁开发、本地静态构建、Actions 模拟、打包与后端 API 使用说明。
- **`patches/shield/`**：按功能拆分的 qBittorrent 补丁集（`common/` 与按需覆盖的版本目录）。
- **`packaging/`**：`.deb`、Synology `.spk`、fnOS `.fpk` 与 Docker 打包脚本及说明。
- **`scripts/` & `tests/`**：本地/CI 共用的静态构建封装、矩阵生成及回归测试。

## Bash 脚本规范
- **运行环境**：目标为 Linux（Alpine、Debian/Ubuntu）上的 Bash 4.x+。
- **Shebang**：Bash 脚本统一使用 `#!/bin/bash`。
- **文件扩展名**：Bash 脚本用 `.bash`；纯 POSIX Shell 脚本用 `.sh`。
- **变量规范**：所有变量展开加双引号（`"$var"`）；脚本局部变量全小写，导出环境变量与 Docker 配置项全大写。
- **路径检测**：获取脚本所在目录优先使用 `$BASH_SOURCE`，不使用 `$0`。
- **输入输出**：使用 `printf '%s'` 或 `printf '%b'`，**禁止使用 `echo`**。
- **代码风格**：遵循 [Google Shell 风格指南](https://google.github.io/styleguide/shellguide.html)，使用 `shfmt -s -bn -ci -sr -i 0` 格式化并通过 `shellcheck -x` 检查。
- **语法能力**：在能提升健壮性的场景合理使用 Bash 特性（如关联数组、参数展开）。
- **错误处理**：按函数显式检查退出码，避免盲目依赖全局 `set -e`。
- **参考资料**：复杂 Bash 逻辑优先查证 [mywiki.wooledge.org](https://mywiki.wooledge.org) 与 [BashFAQ](https://mywiki.wooledge.org/BashFAQ)。

## 仓库专项规则

### 核心构建脚本
- **`qbt-nox-static.bash` / `qbittorrent-nox-static.sh`**：保留上游关联数组（`declare -A`）与版本比较逻辑，不擅自简化；两份脚本除 `qbt_legacy_mode` 默认值（`no` vs `yes`）外保持同步。
- **`qi.bash`**：专注于系统/架构检测与二进制校验的快速安装脚本。
- **`shield.bash`**：修改 qBittorrent 源码、整理或同步补丁、处理应用冲突、维护检出与导出脚本时，使用 [shield-patch-workflow](.agents/skills/shield-patch-workflow/SKILL.md)。不将未验证的修改或上游源码树提交到根仓库。

### 工具链与静态链接
- **静态链接**：工具链二进制同时传递 `-static` 与 `--static`，避免遗漏 POSIX 线程等基础依赖。
- **LTO 与链接器**：
    - `userdocs/musl-cross-make` 为动态链接工具链，支持 LTO（`-flto`）与 `mold`。
    - **构建脚本**：设置 `qbt_linker_mold=yes`。
    - **原生工具链**：传递 `-fuse-ld=mold`。
- **LDFLAGS**：仅在最终链接阶段设置链接器参数。
- **OpenSSL**：不要使用 `openssl -static`（会禁用线程支持）；在 musl 上使用正确的 `-static-pie` 参数。

### 系统与架构差异
- **系统识别**：使用 `source /etc/os-release` 判断 `ID` 与 `ID_LIKE`。
- **架构差异**：注意 `armhf` 在 Debian/Ubuntu 下对应 ARMv7，而在 Alpine 下对应 ARMv6。

## GitHub Workflows
- **作业依赖**：引用前置作业输出时必须显式声明 `needs`。
- **动作版本**：使用经核实的最新稳定版本并固定到具体 commit SHA。
- **CLI 追踪**：使用 `gh run list` 与 `gh run watch` 跟踪工作流运行状态。

---

# 专长代理约定

## bash-expert
- **职责**：Bash 脚本与 Unix/Linux 构建系统专家，严格遵循本文件各项规范，优先保证引用安全、显式错误处理与单一职责，禁用 `echo`，统一使用 `printf`。
