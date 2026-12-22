# qBittorrent-ShieldEdition 需求与目标

本项目基于 `userdocs/qbittorrent-nox-static` 创建 `qBittorrent-ShieldEdition` 分支。

## 1. 构建、打包与兼容目标

### 构建系统
- 制作类似 PaperMC/Paper 思路的**脚本化现场补丁构建工具**（不使用 Java/Gradle）：本分支对 qBittorrent 的全部改动必须按功能拆分为多个 `.patch` 文件，在编译时自动应用，便于随上游版本演进维护。
- 初期支持上游最新两个稳定发行版（当前基线为 `5.3.1`、`5.3.0`，配置见根目录 `shield-versions`）。
- 同时包含 `libtorrent` LT1 与 LT2。

### 打包格式与发布渠道
- 参照 SynoCommunity 打包方式，提供 Synology `.spk` 与 fnOS `.fpk` 套件包。
- 添加 Debian `.deb` 打包。
- 添加 Docker 镜像支持（参照 LinuxServer 风格）。
- 所有构建与打包流程均需同时支持 **GitHub Actions**（使用经核实的最新稳定组件）与**本地手动操作**，共用同一套入口脚本，便于本地模拟。

### 目标架构（与 `qbittorrent-nox-static` 一致）
`x86` `x86_64` `armhf` `armv7` `aarch64` `s390x` `powerpc` `ppc64el` `mips` `mipsel` `mips64` `mips64el` `riscv64` `loongarch64`

> 说明：打包脚本按各发行版/NAS 平台实际支持的 ABI 映射输出，不伪造平台不支持的架构映射。

---

## 2. 编码与插件化约束

- 通过最小化更改实现目标，避免大范围侵入式修改导致补丁难以维护。
- 编码风格、约定与设计遵循 qBittorrent 现有代码与 Contributor Guideline。
- 优先使用 `libtorrent/extensions`（`torrent_plugin` / `peer_plugin`）实现 Peer 过滤、握手修改与拦截逻辑，尽量不侵入 libtorrent 或 qBittorrent 主干，不为此新建动态插件加载框架。

---

## 3. 指纹与核心功能需求

### 客户端指纹
- **PeerID**：保持上游不变（`-qB...`）。
- **客户端名称**：从 `qBittorrent/x.y.z` 改为 `qBittorrent-ShieldEdition/x.y.z`。
- **私有种子模式**：当反吸血的“忽略私有种子”启用时，向私有种子的 Peer 发送的扩展握手客户端名称改为 `qBittorrent-ShieldEdition/x.y.z (PTMode)`。

### `/api/v2/transfer/banPeers` 段封禁支持
- 从上游 [PR #24069](https://github.com/qbittorrent/qBittorrent/pull/24069) 抓取并合入 IP 段 / CIDR 封禁支持。

### 反吸血引擎与 WebUI 选项卡（“反吸血”）
- **忽略私有种子**：默认选中；勾选后，下方所有 Shield 过滤器（含规则、IP 订阅、封禁未知 Peer、Shadow Ban）全部忽略私有种子。
- **PeerID 与 ClientName 过滤器**：
    - 类似 PeerBanHelper，支持 `startswith`、`endswith`、`contains`、`equals` 与 `regex` 五种匹配模式。
    - 两种规则均需支持**备注（comment）**，随规则持久化保存，不参与匹配。
- **订阅 IP 过滤器**：
    - 支持添加一个或多个网络 IP 过滤器列表（例如 `https://github.com/PBH-BTN/BTN-Collected-Rules/blob/main/combine/all.txt`）。
    - 支持用户配置更新间隔时间，默认 `30` 分钟。
- **封禁未知 Peer（参考 qbEE）**：
    - 参见 [qBittorrent-Enhanced-Edition@be73f06](https://github.com/c0re100/qBittorrent-Enhanced-Edition/commit/be73f06900a35ab294c56cfaf968bb6086ec562b)，放在“反吸血”选项卡下（不放在“高级”），并遵守“忽略私有种子”。
    - 勾选后，对不提供 PeerID 或不提供 PeerClientName 的连接自动断开拒绝（按本分支明确需求判定，不附加地域限制）。
- **Shadow Ban（参考 qbEE `shadowBanPeer`）**：
    - 参见上述 qbEE 提交中的实际实现：对配置 IP 列表内的 Peer 吞掉上传请求且阻止本地向其发起下载请求（不断连，不自动将过滤命中加入封禁历史），遵守“忽略私有种子”。
- **统计信息**：
    - 仅统计当前 BitTorrent session 累计拒绝的 Peer 连接次数（最多可按每个 torrent task 单独统计累计总量），**不保存或追踪具体的被拒 Peer 列表/历史**，避免内存占用增长。

### `/api/v2/sync/torrentPeers` 扩展字段
- `ext_raw_peer_id_client`：未经任何处理的原始 PeerID 字节，使用 Base64 编码为字符串。
- `ext_raw_peer_name_client`：未经任何处理的扩展握手 ClientName（`v` 字段）字节，使用 Base64 编码为字符串。
- `ext_peer_info`：JSON 对象，对应 [libtorrent `peer_info`](https://www.libtorrent.org/reference-Core.html#peer_info) 的公开数据字段，其中 `flags`（`peer_flags`）等位集转换为数字发送。

---

## 4. 当前实现进度与边界

| 范围 | 当前状态 | 说明 |
| --- | --- | --- |
| 现场补丁构建与 CI/打包 | 已完成（`x86_64` 已实测） | `shield.bash`、11 个拆分补丁、`scripts/build-static.bash`、`packaging/`、`.github/workflows/shield-build.yml`；`dist/` 静态包为 8 补丁基线，其余 13 架构未实编，NAS 仅管理器模拟且 FPK 未签名 |
| 后端插件、指纹与 WebAPI | 已完成（LT1/LT2 各 43 断言通过） | 30 秒缺 `v` 宽限到期与 Shadow 本地下载 `write_request` 未实测 |
| WebUI“反吸血”选项卡 | 已完成（补丁 `0009`） | 已在调试构建验证中英文渲染、全部 `shield_*` 字段及规则 `comment` 往返、HTTP 400 提示修复；真实浏览器点击未单独自动化 |
| 私有社交扩展协议 | 已完成（补丁 `0010`–`0011`） | 后端 BEP-10 / WebAPI 与 WebUI Peer 列及详情模态框均已完成并通过双 LT 回归与 Code Review；详见 [private-protocol.md](private-protocol.md) |
