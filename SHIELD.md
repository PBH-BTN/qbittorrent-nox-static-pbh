# qBittorrent-ShieldEdition

本项目基于 `userdocs/qbittorrent-nox-static`，以 Bash 和 Git 补丁维护 qBittorrent 的修改，不使用 Java/Gradle。

## 当前范围

- qBittorrent 版本由 `shield-versions` 管理，架构由 `shield-architectures` 管理；同时保留 LT1/LT2 构建。
- 功能补丁位于 `patches/shield/common`，按功能提交后导出，不直接修改下载缓存作为交付。
- 后端通过 libtorrent 的 torrent/peer 插件进行过滤、握手捕获和 shadow ban，没有新增动态插件加载框架。
- WebUI“反吸血”选项卡（`0009`）及 `specs/private-protocol.md`（`0010` 后端 `ph_socialext` 插件/WebAPI + `0011` WebUI Peer 列与详情模态框）均已实现并通过调试构建/协议线验证（`dist/` 内的静态产物仍对应 8 补丁基线，待按需统一重编）。

## 补丁开发

在 ShieldEdition 根目录运行 `checkout`，然后用 IDE 直接打开 `qbittorrent-5.3.1/`。这里是完整的 qBittorrent 源码，每个补丁都已变成一个 Git 提交。省略版本时使用 `shield-versions` 的第一项。

```bash
./shield.bash checkout 5.3.1
cd qbittorrent-5.3.1
git log --oneline shield-base-5.3.1..HEAD

# 在 IDE 里改源码，按功能提交。新文件用 git add 单独加入。
git add -p
git commit -m "Shield: describe the change"
git rebuild-patches

# 回到 ShieldEdition，检查并提交生成的补丁。
cd -
./shield.bash check-patches
git status --short -- patches/shield
git add -A -- patches/shield
git diff --cached --stat
git commit -m "Update Shield patches"
```

`git rebuild-patches` 在源码根目录和子目录都可用，等价于在外层运行 `./shield.bash rebuild 5.3.1`。它按顺序把基线之后的线性提交导出为 `.patch`，不会替你提交外层仓库。若修改的是已有补丁，可在源码仓库用 `git commit --amend` 修改最后一条提交，或用 `git commit --fixup <提交>` 和 `git rebase -i --autosquash shield-base-5.3.1` 合并到较早的提交，再导出。

### 继续开发与同步

- `checkout` 复用 `.work/qbittorrent-<版本>`，根目录入口只是指向它的相对符号链接。已有 `init` 工作区不用迁移。重复 `checkout` 不会重放已应用的提交，也不会清理本地改动。
- 外层拉取了新补丁后，在根目录用 `./shield.bash apply 5.3.1` 显式重放。`init` / `apply` 会拒绝覆盖未提交的修改或未导出的提交。切换工作区导出前，先确认它包含最新补丁，避免用旧提交覆盖新系列。
- 遇到冲突时，在提示的源码目录解决冲突、`git add`，再 `git am --continue`，Git 会继续应用余下的补丁。全部完成后再导出。要放弃本次重放，用 `git am --abort`。

默认导出到 `patches/shield/common/`。存在版本覆盖时不允许直接改写 `common`。若仅维护 `5.3.0`，在 `qbittorrent-5.3.0/` 中运行 `git rebuild-patches --target 5.3.0` 导出该版本的完整系列；`.complete-series` 会使它不再叠加 `common`。未使用完整系列时，版本目录中同名补丁覆盖 `common`，最终按文件名排序。

## 本地静态构建

需要 Linux、Docker 兼容运行时及网络。首次构建会下载交叉工具链和依赖。跨架构构建需要在 Docker 宿主机上使用 QEMU 和 binfmt_misc 执行目标架构的 Qt 工具。请先安装发行版的 qemu-user-static 和 binfmt-support 或等效组件，确认 /proc/sys/fs/binfmt_misc 下对应的 qemu-* 项已启用且 flags 包含 F。脚本只读检查注册状态，x86_64 宿主构建 x86 时假定内核支持 32 位程序。

```bash
bash scripts/build-static.bash --version 5.3.1 --arch x86_64 --libtorrent 2.0
bash scripts/build-static.bash --version 5.3.1 --arch x86_64 --libtorrent 1.2
```

输出为 `dist/<版本>/lt<1.2|2.0>/<架构>/qbittorrent-nox`；工作目录为 `.work/static`。如需限制上游 `nproc` 驱动的并发，可设置 `SHIELD_CPUSET` 为本机允许的 CPU 列表，例如 `SHIELD_CPUSET=0-3`，不要假定容器一定能使用 CPU 0。

每次运行会将构建驱动、入口脚本及补丁冻结到 `.work/build-input`，以只读挂载覆盖容器内的对应路径。这样编辑仓库脚本不会破坏正在运行的 Bash 进程；依赖缓存和构建产物仍写入原工作目录。

统一入口不读取用户的 `.qbt_env`；检测到该文件会拒绝运行，以免本地与 CI 配置悄然不同。需要自定义配置时使用 `shield.bash build`。

架构列表表示构建目标，不表示全部目标已实际交叉编译和运行。打包平台有自己的支持范围，不能把 NAS 或发行版不支持的 ABI 改个名字就声明支持。

## GitHub Actions 与本地模拟

`.github/workflows/shield-build.yml` 的手动入口可选择版本、架构和 LT 系列；`all` 生成完整矩阵。默认只选 `x86_64`，避免无意启动 56 个重型构建。PR 只运行补丁检查，不自动发布镜像或包。

```bash
python3 scripts/ci-matrix.py --version all --arch all --libtorrent all
act -W .github/workflows/shield-build.yml -l
act workflow_dispatch -W .github/workflows/shield-build.yml \
  --input version=5.3.1 --input arch=x86_64 --input libtorrent=2.0
```

`act -l` 只验证工作流发现，不代表真正运行成功。实际模拟需要能访问 Docker、足够的磁盘空间及支持当前 Action Node 运行时的 runner 镜像；也可直接运行同一 Bash 构建和打包入口。

Action 引用固定到经核实的稳定发行版 SHA，沿用仓库 Renovate 配置进行后续更新；“最新”需要持续核实，不是永久保证。

新增工作流已通过 actionlint。其余继承的上游工作流仍有基线诊断，包括未定义矩阵字段、输入声明及内嵌 ShellCheck；不能据此宣称整个仓库的 CI 已通过。Ubuntu 26.04 标签被检查器静态列表标为未知，也不等于实际没有相应 runner。

## 打包

完整说明和架构映射见 [packaging/README.md](packaging/README.md)。示例：

```bash
bash scripts/install-fnpack.bash .work/tools
FNPACK="$PWD/.work/tools/fnpack" bash packaging/package-all.bash \
  --binary dist/5.3.1/lt2.0/x86_64/qbittorrent-nox \
  --version 5.3.1 --arch x86_64 --libtorrent 2.0 \
  --formats deb,spk,fpk,docker --output dist/packages
```

安装脚本下载官方 fnpack 1.3.4 并检查固定 SHA256。默认 FPK 为官方工具生成的 **unsigned/local-debug** 包，不能将其当作可发布的可信签名包；正式签名需事先导入自己的证书后使用 `--fpk-sign`。Docker 默认生成归档，不 push。

NAS 服务脚本的本机环境模拟、静态探针封装测试与真实 NAS 安装、真实 qBittorrent 静态产物测试是不同证据。当前没有声称通过 DSM/fnOS 实机安装。

## 验证状态（x86_64，八补丁）

最终静态二进制与四格式包已在本机实证构建、校验，证据位于被 gitignore 的 `.work/`，发布产物位于同样被忽略的 `dist/`，校验和为 `dist/SHA256SUMS`：

- LT2：`qBittorrent v5.3.1` / libtorrent `2.0.16.0`，静态二进制 SHA256 `d6a6470711870eb8ed23f42f69c25986fbbe5a6299854ae54f5a64b452ca7668`。
- LT1：`qBittorrent v5.3.1` / libtorrent `1.2.20.0`，静态二进制 SHA256 `8d4c5a495cde6ae3ff3d5b1a604b5a622b1724dbe3d146151c6db563330ef110`。
- 两者均通过 `tests/runtime-antileech.py` 原 43 条断言（exit 0），并经 ABI3/buildInfo 检查；证据 `.work/runtime-test/static8-lt{1,2}/report.md` 与 `.work/logs/runtime-static8-lt{1,2}.log`。
- 两者均用 `packaging/package-all.bash` 生成 deb/SPK/FPK/Docker 四包并逐包解包 `cmp`、SHA256 比对、`docker load` 实跑；证据 `.work/verification/static8-packages/lt{1,2}/report.md`。FPK 为官方工具生成的 unsigned/local-debug 包。

`dist/` 与 `.work/` 均不入库：`dist/SHA256SUMS` 用于本地发布校验，重新构建后需重新生成。以下边界仍未覆盖：30 秒缺 `v` 宽限期到期、shadow 本地下载 `write_request` 方向、真实 NAS 实机及可信签名安装、WebUI（暂缓）。

## 后端配置

通过 `/api/v2/app/preferences` 读取，通过 `/api/v2/app/setPreferences` 提交 JSON：

```json
{
  "shield_ignore_private_torrents": true,
  "shield_peer_id_rules": [
    {"matchType": "startswith", "pattern": "-EX", "enabled": true, "comment": "备注"}
  ],
  "shield_client_name_rules": [
    {"matchType": "regex", "pattern": "^Example/", "enabled": true, "comment": ""}
  ],
  "shield_ip_subscriptions": [],
  "shield_ip_update_interval": 30,
  "shield_ban_unknown_peers": false,
  "shield_shadow_ban_enabled": false,
  "shield_shadow_banned_ips": []
}
```

- `matchType` 支持 `startswith`、`endswith`、`contains`、`equals`、`regex`；备注随规则保存，不参与匹配。
- 默认忽略私有种子；元数据未取得时不会擅自将种子当作公开种子过滤。该豁免同时约束规则、订阅、未知 Peer、shadow ban。
- PeerID 规则按原始字节的 Latin-1 文本匹配；客户端规则按扩展握手 `v` 的 UTF-8 文本匹配。API 原始字段始终保留字节，不由格式化客户端名称反推。
- 未知 Peer 判定针对全零 PeerID、没有扩展握手能力或扩展握手没有客户端名称。对声明支持扩展握手但暂未发送它的连接，等待 30 秒，不在普通握手刚到时误拒绝。
- shadow ban 使用明确配置的单个 IP，吞掉双向块请求而非主动断连，不维护自动封禁历史。
- 更新间隔单位分钟，默认 30；0 停用定时器。订阅地址改变会撤销旧列表和缓存，同一订阅刷新失败则保留现有规则。
- `shield_rejected_peers` / `shield_statistics` 提供当前 session 的累计次数与更新状态；不保存被拒 Peer 列表。非法规则返回 HTTP 400，不以静默丢弃规则掩盖错误。

`/api/v2/sync/torrentPeers` 新增：

- `ext_raw_peer_id_client`：原始 20 字节 PeerID 的 Base64。
- `ext_raw_peer_name_client`：原始扩展握手 `v` 字节的 Base64；没有提供时为空。
- `ext_peer_info`：当前 LT 版本/ABI 可用的 `peer_info` 数据字段，flags 等位集为数字；`time_duration` 字段为毫秒，端点为 `{address, port}`，pieces 为布尔数组，pid 为 Base64。不伪造当前 ABI 中不存在的字段。

## BiglyBT DHT 打洞

桌面版和 WebUI 在 **高级** 选项中提供 `Enable BiglyBT DHT hole punching`，Web API 字段为 `biglybt_hole_punch`，默认开启。需要 DHT 和双向 µTP，使用 IPv4 监听套接字。关闭该选项或启用代理、匿名模式会停止服务。AutoSTUN 可独立开关。

- **主动端** 在有元数据的公开种子连接失败后，按对端的 IP 和端口查找其发布的中间节点，协调打洞并用同一套接字重试 µTP。每个监听接口每分钟至多发起一次。
- **被动端** 通过 `dht.biglybt.com:6881` 引导进入 Azureus DHT，向中间节点注册并发布联系信息，每 50 秒续期。只处理当前中间节点发来的对端连接请求。
- **中间节点** 验证请求方能否收到回包，仅向已绑定的目标发送连接通知。每个监听接口最多保留 8 个绑定，5 分钟未续期即失效。中间节点不转发种子数据。

即使没有活动下载，启用期间也会进行引导、注册和维护。DHT 节点与中间节点可以看到公网端点，协调报文不包含种子哈希。关闭后远端记录按各自的有效期过期。对端的发现端口与发布端口不一致、UDP 被阻断或 NAT 映射随目的地址变化时，打洞可能失败。

检出补丁源码后，使用已安装的 Qt 6、libtorrent 和 C++20 编译器运行离线测试。将 `ver` 设为已检出的版本（例如 `5.3.0` 或 `5.3.1`）。测试在进程内交换报文，不接入公网。

```bash
ver=5.3.1
src="qbittorrent-${ver}/src/base/bittorrent"
read -r -a flags <<< "$(pkg-config --cflags --libs Qt6Core Qt6Network libtorrent-rasterbar)"
c++ -std=c++20 -I"$src" tests/biglybt-punch.cpp "$src/biglybtpunch.cpp" "${flags[@]}" -o .work/biglybt-punch-test
.work/biglybt-punch-test
```

## AutoSTUN

在原生桌面版 **工具 → 选项 → AutoSTUN** 或 WebUI 设置的 AutoSTUN 选项卡中启用。默认关闭，适用于允许外部新连接的 IPv4 NAT。开启后会直接访问配置的服务器，服务器能看到出口地址。代理和匿名模式下暂停，I2P 和 IPv6 不使用这些映射。映射成功只表示取得了外部端点，公网入站还取决于 NAT 过滤和防火墙。

TCP、UDP 分开探测。BT TCP 使用监听端口主动连接 TCP STUN，HTTP 保活默认向 `qq.com:80` 发送 `HEAD /` 并请求连接复用，不跟随跳转。服务端可能关闭连接，下次保活会重连。uTP 和 DHT 共用实际 UDP Socket，UDP 保活服务器需响应 STUN Binding。

自动策略下 Tracker 优先 TCP，DHT 优先可用的 uTP。有效映射优先于手动配置的宣告端口。BEP 10 握手的 `p` 提供 TCP 回连端口，DHT PORT 消息提供 UDP 端口。标准 PEX 传播其他 Peer 的端点，不能同时为本机发布两个不同端口。映射无效时恢复原有端口选择。详见 [设计和测试计划](specs/autostun.md)。

WebAPI 沿用 `/api/v2/app/preferences` 和 `/api/v2/app/setPreferences`，下表字段统一加 `shield_autostun_` 前缀。

| 字段 | 用途 |
| --- | --- |
| `enabled` | 布尔开关 |
| `strategy` | `auto`、`tcp`、`utp` |
| `tcp_servers`、`udp_servers` | 各 1 至 16 个 `host:port` 字符串 |
| `tcp_keepalive_servers`、`udp_keepalive_servers` | HTTP 和 UDP STUN 保活列表，格式同上 |
| `tcp_keepalive_interval`、`udp_keepalive_interval`、`refresh_interval` | 5 至 3600 秒，默认分别为 30、15、300 |
| `defaults` | 只读预设 |

`GET /api/v2/shield/autoStunStatus` 返回 `supported`、`enabled` 和按本地监听端点组织的 `listeners`。端口值为零表示没有 AutoSTUN 覆盖。`POST /api/v2/shield/autoStunRefresh` 重新加载已保存的配置并探测，两次请求至少间隔 5 秒。

开发构建先在对应版本的 libtorrent 源码上应用 `patches/libtorrent/<版本>/autostun.patch`，重新构建并安装匹配的头文件和库，再编译 ShieldEdition。静态构建沿用现有版本补丁加载流程。运行时回归需在有非回环 IPv4 的独立 Linux 容器内安装 Python 3 和 `python3-libtorrent`，运行 `python3 tests/runtime-autostun.py /path/to/qbittorrent-nox`。测试使用临时配置、本地 STUN、HTTP、Tracker、DHT 和模拟 SAM 服务，禁止对生产实例运行。

## 验证边界

```bash
bash tests/patch-workflow.bash
bash shield.bash check-patches
```

补丁应用、动态依赖开发构建、完整静态构建、容器/套件生命周期、NAS 实机安装分别记录结果，不能互相替代。当前会话的详细构建和运行时日志保存在 `.work/logs`；该目录不入库，不写入本机绝对路径到公开模板。
