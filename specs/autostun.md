# AutoSTUN 实施计划

目标是在支持端点无关映射和过滤的 IPv4 NAT 上接受 BT TCP、uTP 和 DHT 入站。默认关闭。STUN 发现的映射不等于已验证入站，界面必须区分。IPv6、I2P Destination 和 SAM 沿用原有路径。

## 阶段与验收

1. 核对 libtorrent 1.2.20、2.0.16 的监听、Tracker、DHT、扩展握手和 PEX 路径。按监听地址隔离状态。
2. TCP 从同一本地监听端口主动建立连接，UDP 复用 uTP、DHT 的套接字。校验响应来源、事务、长度和映射。分别测试仅 TCP、仅 uTP、禁用 DHT 和禁用 uTP。
3. 支持独立的 TCP、UDP STUN 与保活服务器列表、超时轮换、交叉检查、退避和定时刷新。映射不稳定、过期、网卡切换或停用时撤销覆盖。遵守接口绑定、代理和匿名设置。
4. 仅对公网 IPv4 生效。优先有效 AutoSTUN 映射，再走原有 UPnP、NAT-PMP 和监听端口逻辑。变化时防抖并遵守 Tracker 最小间隔。私有种子维持原有发现限制。
5. WebUI 独立选项卡，复用 preferences 与 setPreferences，提供状态、立即探测、恢复默认服务器、保活间隔、刷新周期和宣告策略。支持动态生效。
6. 验证两版 qBittorrent 和两版 LT 的补丁、构建、WebAPI、模拟 NAT 和独立 Peer 入站握手与传输。记录未覆盖环境，更新 SHIELD.md 和 MEMORY.md。

## 宣告选择

| 用途 | 自动策略 |
| --- | --- |
| HTTP、HTTPS、UDP Tracker | TCP 优先，其次已启用的 uTP |
| DHT announce_peer | uTP 优先，复用 UDP 源端口，否则显式 TCP 端口 |
| DHT PORT | UDP 映射，与 uTP 开关无关 |
| BEP 10 p | 仅 TCP 监听端口 |
| BEP 11 PEX | 保留其他 Peer 端点及传输标志，禁止插入自身或伪造双端口 |

映射异号时允许优先 TCP 或优先 uTP，单次宣告仅给出一个端口。避免向同一 Tracker 重复登记。I2P 混合模式按实际连接和 Tracker 路径隔离，禁止将公网映射带入 I2P。测试代理、匿名、网卡重绑、失败回退和同号、异号、单侧成功场景。

## 实施边界

- TCP、UDP 各预置三个 STUN 服务器。TCP 保活单独从监听端口连接 `qq.com:80`，发送 HTTP/1.1 HEAD 并请求 keep-alive。服务端主动关闭时下次重连，不跟随跳转。UDP 保活使用独立的 STUN Binding 列表。
- 两版 LT 的补丁只负责监听接口、Socket 复用、收包分发和协议端口选择。共享的 STUN 编解码、探测状态、配置与宣告策略放在 qBittorrent 补丁 `0016`。WebAPI、WebUI 和原生 Qt 设置页分别由 `0017`、`0018` 和 `0019` 提供。
- 多服务器时首次等待连续两次一致的映射，后续变更立即撤销覆盖，确认后再启用。每 30 秒合并变更，沿用原有 Tracker 最小宣告间隔。
- 在没有打过补丁的 LT 上，状态接口返回 `supported=false`。客户端不会创建额外的随机 UDP Socket。
