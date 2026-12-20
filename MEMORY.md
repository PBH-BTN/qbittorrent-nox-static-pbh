# 项目记忆：qBittorrent-ShieldEdition

本文件作为跨会话的持久化上下文记录，供代理快速对齐当前进度、已定决策与关键约束。

## 项目状态
- **当前分支**：`qBittorrent-ShieldEdition`（基于 `[OWNER]/qbittorrent-nox-static`）。
- **支持目标**：`shield-versions`（`5.3.1`、`5.3.0`）、libtorrent `1.2`（`v1.2.20`）与 `2.0`（`v2.0.16`）、`shield-architectures` 所列 14 种架构。
- **当前里程碑**：后端反吸血、WebUI 反吸血选项卡（补丁 `0009`）、`ph_socialext` 后端与 WebUI 扩展（补丁 `0010`–`0011`）、现场补丁工作流、四格式打包（`deb`/`spk`/`fpk`/`docker`）、本地/CI 共享入口及 `x86_64` 8 补丁静态交付物均已完成并验证。

## 关键技术决策
- **需求与规范目录**：需求目标、协议规范统一归档在 `specs/`（`specs/goal.md`、`specs/private-protocol.md`），避免与上游 `docs/` Astro 站点混淆。
- **现场补丁工作流**：`./shield.bash checkout [版本]` 将完整源码工作区 `.work/qbittorrent-<版本>` 暴露为根目录同名链接，复用已有开发现场。源码中正常提交后用 `git rebuild-patches` 导出，根仓库只提交补丁（`patches/shield/common/` 下 14 个），详见 `SHIELD.md`。别名配置在项目的上游镜像，不改全局 Git 配置。两个上游驱动脚本除 `qbt_legacy_mode` 默认值（`no` vs `yes`）外保持一致。
- **插件化边界**：Peer 过滤、BEP-10 原始 `v` 捕获、私有种子 `(PTMode)` 后缀、未知 Peer 拒绝与 Shadow Ban 均通过内置 `lt::torrent_plugin` / `lt::peer_plugin`（`NativeTorrentExtension`）实现，不修改 libtorrent 源码，不新建动态插件框架。
- **私有种子豁免与计数原则**：`shield_ignore_private_torrents`（默认 `true`）统一约束规则、IP 订阅、未知 Peer 拒绝与 Shadow Ban；现有全局/手动封禁保持上游逻辑。统计只记录拒绝总数（及按种子计数），不保存被拒 Peer 历史列表。
- **后端 API 契约**：`/api/v2/app/preferences` 与 `setPreferences` 读写经校验的 `shield_*` 配置（规则含 `matchType`、`pattern`、`enabled` 及可选 `comment`；非法规则返回 HTTP 400）。`/api/v2/sync/torrentPeers` 额外返回 `ext_raw_peer_id_client`、`ext_raw_peer_name_client`（原始字节 Base64）与 `ext_peer_info`（含数字 `flags` 位集）。
- **构建与打包一致性**：`scripts/build-static.bash` 与 `packaging/package-{deb,spk,fpk,docker,all}.bash` 供本地手动与 `.github/workflows/shield-build.yml` 共用（`scripts/ci-matrix.py` 生成 56 组构建矩阵并按平台支持矩阵分发格式）。FPK 固定使用官方 `fnpack` `1.3.4`（已核验 SHA-256），默认生成未签名本地调试包，正式签名需配合 `--fpk-sign`。
- **当前交付边界**：WebUI 反吸血选项卡（`0009`）与 `ph_socialext` 后端/WebUI（`0010`–`0011`）已完成并通过 Code Review 与双 LT 调试构建实测；`dist/` 中的 x86_64 静态交付物仍为 8 补丁基线，待按需重编静态产物并提交根仓库。

## AutoSTUN 增量

- `specs/autostun.md` 记录设计。新增共享补丁 `0012`（STUN、HTTP 保活、映射策略）、`0013`（配置和状态 API）、`0014`（WebUI 和简体中文）。原有 11 个补丁不变。
- LT 的改动独立于反吸血插件。`patches/libtorrent/{1.2.20,2.0.16}/autostun.patch` 为每个 IPv4 监听接口提供网络线程回调和宣告选择。必须配套构建库与头文件。TCP 保活默认使用 `qq.com:80`，服务端关闭后下次重连。UDP STUN 与 uTP、DHT 共用 Socket。
- 两版 qBittorrent 均通过 14 补丁重放，双 LT 补丁通过应用检查。四种组合完成 Linux x86_64 动态构建。`tests/runtime-autostun.py` 验证 TCP 入站、uTP 转发下载、私有 Tracker、BEP 10 握手、DHT 报文、匿名模式、撤销与恢复。WebUI 通过浏览器保存回读。上游仅在 LT2 启用 SAM 配置，该路径通过模拟 SAM 的 I2P Tracker 隔离检查。
- 尚未验证真实运营商 NAT1 入站、公网 I2P 网络和多架构静态打包。下文记录之前的独立基线。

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
