# 项目记忆：qBittorrent-ShieldEdition

本文件作为跨会话的持久化上下文记录，供代理快速对齐当前进度、已定决策与关键约束。

## PR #5 双向打洞和中间节点

- 补充评审后，60 秒主动打洞间隔由监听器维护，AutoSTUN 更新端口不会重置计时。离线测试可指定检出的版本。Qt 6.8.3 和 Boost 1.86.0 下，两版 libtorrent 对应的 autostun.cpp、biglybtpunch.cpp 均通过 MinGW 语法检查。
- 共享补丁 0020 及两版 libtorrent 的 autostun.patch 增加被动端和中间节点。现有高级选项统一控制三种角色。每个 IPv4 监听接口独立注册、发布、续期和验证请求方，最多服务 8 个绑定，不转发下载流量。
- 默认跟随 DHT 的隐式 UDP 端口，显式宣告和 AutoSTUN 映射优先。关闭功能、DHT 或任一方向的 µTP 时丢弃会话状态。远端绑定和记录按期限失效。
- qBittorrent 5.3.1 和 5.3.0 均能应用 20 个补丁，两版 libtorrent 原生补丁均通过应用与 session_impl.cpp 语法检查。tests/biglybt-punch.cpp 使用 Qt 和两版 libtorrent 的解码器通过离线三端测试，覆盖双向打洞、端口改写、首包丢失、拒绝未授权连接、续期和过期。测试未覆盖实际跨 NAT 下载。

## PR #5 打洞评审修复

- 共享补丁 0020 每次打洞重新解析引导域名，超时轮换 IPv4 地址。收到中间节点的成功回复后立即发出探测包，最多等 3 秒获取对端实际端口，超时才使用中间节点报告的端口。
- 两版 libtorrent 都让 µTP 重连沿用打洞的监听套接字，监听失效时放弃本次重试。关闭 DHT 或任一方向的 µTP 会取消打洞，AutoSTUN 仍按入站设置维护映射。
- 本地 Qt 模拟验证了引导地址轮换、直连报文早到和晚到、超时回退、重复回复与取消。5.3.1 和 5.3.0 均通过 20 个补丁重放。两版 libtorrent 补丁均可应用，改动的 peer_connection.cpp、session_impl.cpp、torrent.cpp 均通过 Clang 语法检查。未完整构建客户端或实测多网卡、跨 NAT 互通。

## BiglyBT DHT 主动打洞（初版）

- 共享补丁 0020 与两版 libtorrent 的 autostun.patch 配套。GUI 和 WebUI 高级选项共用 biglybt_hole_punch，默认启用，独立于 AutoSTUN。GUI 依赖缓存键包含 libtorrent 补丁。
- 已有元数据的公开种子连接失败后，按对端端口也是 DHT 端口的假设，在 Azureus IPv4 DHT 查找中间节点，打洞成功后尝试 µTP。每个监听接口每分钟最多发起一次。不发布本机绑定，不担任中间节点。
- 本地 Qt 模拟报文覆盖引导、外部地址修正、查找、打洞与重试回调。5.3.1 和 5.3.0 均通过 20 个补丁重放，libtorrent 1.2.20 和 2.0.16 均通过补丁应用检查。未完成整机编译或真实跨 NAT 互通验证。

## PR #1 第三轮评审

- 在共享补丁 0009 中将 WebUI 反吸血标签移至高级之后。5.3.0、5.3.1 均通过 15 个补丁重放，模拟点击 9 个标签均切换至对应面板。
- Debian 冒烟安装预装 ca-certificates。模块测试使用本机架构，构建入口仅在需要模拟时只读挂载 binfmt_misc。模拟原生和跨架构 Docker 挂载通过。

## PR #1 第二轮评审

- 远程 Shield 系列用 Git 浅克隆暂存，按版本和仓库列表验证完成标记。脚本自带系列仍优先。导出固定 .patch 后缀和 a/、b/ 前缀。
- 共享补丁 0015 将订阅缓存读写统一限制为 256 MiB，超限保留旧缓存并记录警告。5.3.0、5.3.1 均通过 15 项补丁重放。未重新编译或实测超限缓存。
- 隔离测试通过补丁工作流、静态输入与模块、DEB/SPK 和 NAS 生命周期、诊断写入失败清理。Windows 卸载验收仅检查脚本语法。匿名模式切换前已生成的扩展握手仍可能由 libtorrent 稍后入队，插件不能控制回调返回后的编码与发送。

## 项目状态
- **当前分支**：`qBittorrent-ShieldEdition`（基于 `[OWNER]/qbittorrent-nox-static`）。
- **支持目标**：`shield-versions`（`5.3.1`、`5.3.0`）、libtorrent `1.2`（`v1.2.20`）与 `2.0`（`v2.0.16`）、`shield-architectures` 所列 14 种架构。
- **当前里程碑**：后端反吸血、WebUI 反吸血选项卡（补丁 `0009`）、`ph_socialext` 后端与 WebUI 扩展（补丁 `0010`–`0011`）、现场补丁工作流、四格式打包（`deb`/`spk`/`fpk`/`docker`）、本地/CI 共享入口及 `x86_64` 8 补丁静态交付物均已完成并验证。

## 关键技术决策
- **桌面版打包**：`gui_build.yml` 调度 Windows x86_64、Linux 与 macOS 双架构工作流。使用 `shield.bash init` 在独立目录生成源码包，按 `gui_dependencies.json` 锁定上游提交。配置与原生 Qt 功能边界见 `gui_build.md` 和 `NOTE.md`。GUI 启动测试必须配置临时 WebUI 密码，单独设置本机免认证不足以启动服务。
- **需求与规范目录**：需求目标、协议规范统一归档在 `specs/`（`specs/goal.md`、`specs/private-protocol.md`），避免与上游 `docs/` Astro 站点混淆。
- **现场补丁工作流**：`./shield.bash checkout [版本]` 将完整源码工作区 `.work/qbittorrent-<版本>` 暴露为根目录同名链接，复用已有开发现场。源码中正常提交后用 `git rebuild-patches` 导出，根仓库只提交补丁（`patches/shield/common/` 下 14 个），详见 `SHIELD.md`。别名配置在项目的上游镜像，不改全局 Git 配置。两个上游驱动脚本除 `qbt_legacy_mode` 默认值（`no` vs `yes`）外保持一致。
- **插件化边界**：Peer 过滤、BEP-10 原始 `v` 捕获、私有种子 `(PTMode)` 后缀、未知 Peer 拒绝与 Shadow Ban 均通过内置 `lt::torrent_plugin` / `lt::peer_plugin`（`NativeTorrentExtension`）实现，不修改 libtorrent 源码，不新建动态插件框架。
- **私有种子豁免与计数原则**：`shield_ignore_private_torrents`（默认 `true`）统一约束规则、IP 订阅、未知 Peer 拒绝与 Shadow Ban；现有全局/手动封禁保持上游逻辑。统计只记录拒绝总数（及按种子计数），不保存被拒 Peer 历史列表。
- **后端 API 契约**：`/api/v2/app/preferences` 与 `setPreferences` 读写经校验的 `shield_*` 配置（规则含 `matchType`、`pattern`、`enabled` 及可选 `comment`；非法规则返回 HTTP 400）。`/api/v2/sync/torrentPeers` 额外返回 `ext_raw_peer_id_client`、`ext_raw_peer_name_client`（原始字节 Base64）与 `ext_peer_info`（含数字 `flags` 位集）。
- **构建与打包一致性**：`scripts/build-static.bash` 与 `packaging/package-{deb,spk,fpk,docker,all}.bash` 供本地手动与 `.github/workflows/shield-build.yml` 共用（`scripts/ci-matrix.py` 生成 56 组构建矩阵并按平台支持矩阵分发格式）。FPK 固定使用官方 `fnpack` `1.3.4`（已核验 SHA-256），默认生成未签名本地调试包，正式签名需配合 `--fpk-sign`。
- **当前交付边界**：WebUI 反吸血选项卡（`0009`）与 `ph_socialext` 后端/WebUI（`0010`–`0011`）已完成并通过 Code Review 与双 LT 调试构建实测；`dist/` 中的 x86_64 静态交付物仍为 8 补丁基线，待按需重编静态产物并提交根仓库。

## AutoSTUN 与原生 GUI 增量

- `specs/autostun.md` 记录设计。基于 `master` 合并后的 15 个补丁重放并扩展为 19 个共享补丁：`0016`（STUN、HTTP 保活、映射策略）、`0017`（配置和状态 API）、`0018`（WebUI 和简体中文，选项卡位于反吸血之后）、`0019`（原生 Qt 设置页 `AutoStunSettings` 与简体中文翻译）。
- LT 的改动独立于反吸血插件。`patches/libtorrent/{1.2.20,2.0.16}/autostun.patch` 为每个 IPv4 监听接口提供网络线程回调和宣告选择。`scripts/gui_build.py` 会在编译 libtorrent 前自动应用对应版本的 `patches/libtorrent/<版本>/*.patch`。
- `5.3.1` 与 `5.3.0` 均通过全部 19 个补丁重放检查（`shield.bash check-patches`）；`1.2.20` 与 `2.0.16` 锁定提交均通过 `autostun.patch` 应用检查。受限于当前本地沙箱仅提供 Qt 6.4.2，尚未在 Qt 6.8+ 环境实际编译运行 19 补丁原生桌面版与实机界面交互，待 CI / 原生桌面构建验收后再合并 PR #2。

## 桌面版与 PR #1
- 共享补丁 `0011` 的中文翻译已改用两个版本共有的上下文。两版干净源码均可直接应用 14 个补丁，不再依赖预先检出另一版本。补丁 `0012` 统一显示名称，保留配置目录、程序文件名和 WebAPI 版本格式。`0013` 按订阅来源保留缓存并同步匿名模式与扩展发送，`0014` 在 Qt 选项和用户列表复用 Session 和 PeerInfo。
- Debian 13 容器内的 5.3.1 LT2 调试版已通过 46 项本地握手及 API 断言。虚拟显示器实测简体中文设置页、规则保存与 WebAPI 回读，测试 Peer 的邮箱、社交名称和未知扩展均能在用户列表及双击详情中查看。
- 14 补丁版 5.3.1 的 Windows x86_64、Linux 和 macOS 双架构已完成双 LT 原生构建，10 个组合、16 个文件和 SHA-256 清单均通过。5.3.0 已验证补丁重放，尚未重跑新版安装包矩阵。
- CodeRabbit 修复覆盖静态驱动源码路径及远程补丁准备、补丁导出与回滚、NAS 生命周期、Docker 标签、Windows 卸载与 GUI 退出码。含空格路径的补丁工作流和静态输入、双 LT 模块、NAS 打包探针回归通过。

## GUI 验证基线（11 个补丁）
- GitHub Actions 按平台分三次跑完 5.3.0、5.3.1 与 LT 1.2、2.0 的 20 个组合。Windows x86_64 的 EXE 和 ZIP 共 8 个文件，Linux 双架构的 DEB 和 AppImage 共 16 个文件，macOS 双架构的 DMG 共 8 个文件。三份 SHA-256 清单均通过验证。
- 从包内启动客户端，通过回环 WebUI 读写 `shield_ignore_private_torrents`。Windows 执行了静默安装和卸载，Linux 运行解包后的程序，macOS 挂载镜像后启动。未验证真实桌面交互、Windows 正式签名或 Apple 公证。
- 原生界面与品牌变更前的验证基线见上。Debian 13 必须显式安装 `qt6-svg-plugins`。Windows 便携目录含说明文件，防止 ZIP 工具忽略空目录。

## 已验证基线（x86_64，8 补丁静态 + 11 补丁调试构建）
- **补丁与脚本回归**：全部 11 个补丁在 `5.3.1` 与 `5.3.0` 上均干净应用（`bash shield.bash check-patches`）；`tests/patch-workflow.bash`、`tests/build-static-inputs.bash`、`tests/build-static-modules.bash`、`tests/test-ci-matrix.py`、`shellcheck -x` 与 `shield-build.yml` 的 `actionlint` 均通过（继承的上游旧工作流保留 62 条原有基线诊断）。
- **源码开发往返**：在隔离的真实 `5.3.1` 源码上，原 11 个补丁重新导出逐字节一致；新增临时提交后导出的 12 个补丁在两个目标版本均可应用，`5.3.1` 重放前后 Git 树相同。回归覆盖链接根目录和子目录导出、重入保留现场、中间补丁冲突后 `git am --continue` 续接剩余提交。
- **WebUI 反吸血与 `ph_socialext`（11 补丁双 LT 调试构建）**：
    - LT2（`2.0.11`，`.work/build-webui-verify`）与 LT1（`1.2.19`）均完成增量构建链接；8 个受影响后端实现文件通过 LT2 `TORRENT_NO_DEPRECATE` ABI3 语法编译检查（ABI3 尚未静态链接运行 11 补丁）。
    - 双 LT 均通过 `ph_socialext` 全套 HTTP/BEP-10 集成及 Code Review 修复回归（包括 2000 次交替 ID 握手队列限额、256 KiB HTTP/256 provider 上限、`anonymousMode -> eligible` 同连接协商、磁链 `reloadTorrent` 后交换与 `ext_se_socialext_info` 回读）；`tests/runtime-antileech.py` 43/43 断言及 WebUI `en`/`zh_CN` HTTP 渲染（含 `0009`–`0011`）与 Node Mock DOM 单元测试通过。
- **开发构建**：`5.3.1` 与 `5.3.0` 均已通过动态开发构建链接 LT2（`2.0.11`）与独立 prefix 的 LT1（`1.2.19`）。
- **静态发布产物（`dist/5.3.1/lt{1.2,2.0}/x86_64/`）**：
    - **LT1（`1.2.20.0`，static PIE）**：包含静态二进制及 `.deb`/`.spk`/`.fpk`/`.docker.tar`；通过 43/43 运行时握手/API 断言（`.work/runtime-test/static8-lt1/report.md`）及四格式封装与容器生命周期验证（`.work/verification/static8-packages/lt1/report.md`）。
    - **LT2（`2.0.16.0`，ABI3，static PIE）**：包含静态二进制及 `.deb`/`.spk`/`.fpk`/`.docker.tar`；通过 43/43 运行时握手/API 断言及 ABI3 检查（`.work/runtime-test/static8-lt2/report.md`）及四格式封装与容器生命周期验证（`.work/verification/static8-packages/lt2/report.md`）。
    - **校验和**：`dist/SHA256SUMS` 10/10 校验通过（`sha256sum -c`）。
- **未覆盖边界**：其余 13 个目标架构尚未实编；真实 DSM/fnOS 实机与可信签名安装、真实 systemd 服务启动、30 秒缺 `v` 宽限期到期、Shadow 本地下载方向 `write_request`，以及暂停中的 WebUI 均未覆盖。

## 已知陷阱与约束
- **Bash 与仓库规范**：禁止使用 `echo`，统一用 `printf`；变量加引号，局部变量小写、环境变量大写；禁用全局 `set -e`；使用 `shfmt -s -bn -ci -sr -i 0`；保留 `qbt-nox-static.bash` 关联数组；公开文档使用 `[OWNER]/[REPO]` 占位。
- **静态构建与链接**：使用 `-static --static`、`qbt_linker_mold=yes` / `-fuse-ld=mold`、LTO 封装器（`gcc-ar`/`gcc-nm`/`gcc-ranlib`）、`source /etc/os-release`；`armhf` 在 Alpine 为 ARMv6、在 Debian/Ubuntu 为 ARMv7。
- **模块选择行为**：上游 `_installation_modules` 仅执行显式传入的位置参数；`scripts/build-static.bash` 必须按依赖顺序显式传入全部模块（LT1 需含 `iconv`）。
- **非 Git 源码补丁隔离**：在仓库 `.work/` 下对解压的非 Git 源码执行 `git apply` 时，必须把 `GIT_CEILING_DIRECTORIES` 局部设为源码目录的**父目录**（而非源码目录本身），否则 `git` 会向上发现外层仓库并静默跳过补丁。
- **冻结构建输入**：`scripts/build-static.bash` 会将驱动脚本、封装脚本与补丁快照到 `.work/build-input/` 并以只读挂载覆盖容器内规范路径，防止运行期间仓库编辑破坏正在执行的 Bash 进程。
- **ABI3 强类型与接口差异**：静态构建默认启用 `TORRENT_NO_DEPRECATE`（ABI3），`lt::peer_info::connection_type` 变为 `bitfield_flag<uint8_t>`，序列化前须先显式转为 `std::uint8_t` 再转 `int`；`lt::torrent_info::metadata_size()` 在 LT2 ABI3 中已移除，应使用 `QBT_USES_LIBTORRENT2` 分支调用 `info_section().size()`。
- **磁链 `torrent_file()` 与 `reloadTorrent`**：磁链未拿到完整元数据前 `torrent_file()` 指针非空但 `is_valid() == false`，更新 `hasMetadata` 前必须校验 `is_valid()`；磁链元数据就绪后上游 `on_state()` 会暂停并由 `TorrentImpl` 调用 `reloadTorrent` 重建 `ExtensionData`，必须同步替换 `m_shieldState`（并继承 `rejectedPeerCount`），否则新连接的插件状态无法回流到 `fetchPeerInfo()`。
- **LT1 `INT64_MIN` 编解码缺陷**：libtorrent 1.2.x 的 `bencode()` 对 `INT64_MIN` 取反溢出、`int_value()` 无法正确还原该值；编码需使用 `preformatted_type`，解码需解析原始整数文本。
- **构建器工具层与 `dist` 权限**：复用静态缓存需要完整还原同源 Alpine edge 工具包（如 `ninja-is-really-ninja`、`musl-dev`），且预检须先确认缓存实际存在。将产物推广到 `dist/` 后，须将包文件权限设为 `644`（`.docker.tar` 默认 `600`）、可执行文件设为 `755`，再用普通用户验证 `sha256sum -c`。

## 待办事项
- [x] 恢复并完成 WebUI 反吸血选项卡（`src/webui/www`，补丁 `0009`）。
- [x] 完成 `specs/private-protocol.md`（`ph_socialext` 后端插件/WebAPI `0010` 与 WebUI Peer 列/详情模态框 `0011`）及 Code Review 修复。
- [ ] 重编包含全部 14 个补丁的 x86_64 双 LT 静态 `dist/` 产物并整理根仓库 `git commit`。
- [ ] 按需在 CI/本地扩展其余架构构建，并推进真实 NAS 环境、可信 FPK 签名与 systemd 实机验证。
