# ShieldEdition 桌面版功能边界

桌面版包含 qBittorrent 原生 Qt 界面、ShieldEdition 后端和内置 WebUI。反吸血规则、IP 订阅、未知 Peer 拒绝和 Shadow Ban 由同一后端执行。

打开 **工具 → 选项 → 反吸血** 可配置 Peer ID 和客户端名称规则、IP 订阅、私有种子豁免、未知用户封禁与影子封禁。点击“应用”保存。更新间隔为 0 时关闭定时更新，“立即刷新已保存的订阅”只使用已保存的地址。

打开 **工具 → 选项 → AutoSTUN** 可启用 IPv4 NAT 打洞、选择宣告优先级、查看各 IPv4 监听接口实时映射状态并触发探测，以及维护 TCP/UDP STUN 与保活服务器列表和轮询间隔。点击“应用”保存并刷新探测；需要配合包含 AutoSTUN 补丁的 libtorrent 构建。

在种子的用户列表中查看邮箱、社交名称和扩展信息。双击相应单元格查看 `ph_socialext` 详情和原始 JSON。未收到扩展数据时三列均为空。收到合法的空提供者列表时，邮箱和社交名称为空，扩展信息列仍显示 `Details`。

原生设置与 WebUI 共用后端，无需开启 WebUI 即可使用原生界面。外部程序仍可通过 [ShieldEdition WebAPI](specs/private-protocol.md#5-web-api-扩展) 注册和注销扩展信息提供者。

桌面版沿用上游默认配置位置。与官方客户端共存时建议使用单独的 `--profile` 目录，避免共用配置和下载任务。
