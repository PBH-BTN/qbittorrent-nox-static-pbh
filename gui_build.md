# ShieldEdition 桌面版构建

工作流进入默认分支后，在 GitHub Actions 选择 **GUI build and packages** 并手动运行。日常验证可选一个平台、一个版本和一条 libtorrent 分支。选择全部会展开 20 个编译任务，交付 32 个文件。PR 仅检查脚本、矩阵和补丁。工作流只上传 Actions Artifacts，不创建 Release。

| 输入 | 可选值 |
| --- | --- |
| `version` | `all` 或 `shield-versions` 中已锁定的版本 |
| `platform` | `all`、`windows`、`linux`、`macos` |
| `arch` | `all`、`x86_64`、`arm64` |
| `libtorrent` | `all`、`1.2`、`2.0` |
| `use_cache` | 默认开启。关闭时跳过 Qt 和本项目的依赖缓存 |

Windows 仅提供 x86_64。指定 Windows 和 arm64 会在矩阵生成时报告无匹配项。其余两平台的两个架构各用原生 Runner 构建。

## 下载和验证

每个 `gui_qBittorrent-ShieldEdition_<版本>_lt<系列>_<平台>_<架构>` Artifact 包含对应的安装包。解压 Actions 外层 ZIP 后使用文件。将本次运行全部包和 `gui_SHA256SUMS` 解压到同一目录，可在 Linux 上运行 `sha256sum -c gui_SHA256SUMS`。校验文件仅用于核对下载完整性。

- Windows 提供当前用户 NSIS 安装程序和便携 ZIP。便携模式由程序旁的 `profile` 目录启用。保留该目录。安装程序未签名。
- Linux 使用 Debian 13 的 Qt 6.8 和系统依赖。DEB 与发行版的 `qbittorrent` 包互斥。AppImage 包含 Qt 和插件，需要兼容的宿主 glibc、图形环境和驱动。下载后可用 `chmod +x gui_*.AppImage` 恢复执行位。
- macOS 提供分架构 DMG。应用仅作 ad hoc 签名，未经 Apple 公证，Gatekeeper 可能阻止打开。

原生 Qt 界面与 WebUI 的功能差异见 [NOTE.md](NOTE.md)。

## 复现与维护

使用干净、一次性的构建目录和 Python 3.11+。所有命令从仓库根目录运行。在 Linux 上检查矩阵并准备源码。

```bash
python3 tests/gui_matrix.py
python3 scripts/gui_matrix.py --platform linux --version 5.3.1 --libtorrent 2.0
bash scripts/gui_prepare.bash 5.3.1
```

源码准备脚本在独立临时目录调用 `shield.bash init`，核对上游提交并导出已打补丁的源码。将 `.work/gui_source_5.3.1.tar.gz` 和同名 `.sha256` 一起放到目标仓库的 `.work/` 下。按对应的 [Linux](.github/workflows/gui_linux.yml)、[Windows](.github/workflows/gui_windows.yml) 或 [macOS](.github/workflows/gui_macos.yml) 工作流准备相同工具链。以下示例在 Debian 13 x86_64 容器内执行。

```bash
python3 scripts/gui_build.py 5.3.1 2.0 x86_64
bash packaging/gui/gui_linux.bash gui_qBittorrent-ShieldEdition_5.3.1_lt2.0_linux_x86_64 5.3.1
```

Windows 使用 MSVC x64 开发环境和 PowerShell 7，运行 `python scripts/gui_build.py 5.3.1 2.0 x86_64` 后调用 `./packaging/gui/gui_windows.ps1 gui_qBittorrent-ShieldEdition_5.3.1_lt2.0_windows_x86_64`。验收会实际静默安装和卸载，请使用独立测试账户或临时虚拟机。macOS 在对应架构下编译后调用 `bash packaging/gui/gui_macos.bash <包名前缀>`。产物在 `.work/packages/`。不要在不同组合间共用已配置的 CMake 目录。

新增版本时同步维护 `shield-versions` 和 `gui_dependencies.json` 中的上游提交。Windows 与 macOS 使用预编译 Qt、校验过的 Boost 归档，分别从 vcpkg 和 Homebrew 获取 OpenSSL。Linux 使用 Debian 软件源。系统包随发行版更新。AppImage runtime 的 continuous 下载地址会变化，若摘要不符应先核对上游发布文件，再更新锁定值。
