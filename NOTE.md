# ShieldEdition 桌面版功能边界

桌面版包含 qBittorrent 原生 Qt 界面、ShieldEdition 后端和内置 WebUI。反吸血规则、IP 订阅、未知 Peer 拒绝和 Shadow Ban 由同一后端执行。

本次打包没有给 Qt 原生界面添加反吸血设置页、`ph_socialext` Peer 列或详情窗口。需要配置规则或查看扩展信息时，请在桌面客户端的选项中启用 WebUI，然后通过浏览器访问该实例的 WebUI。仅在本机使用时建议绑定回环地址。也可使用 [ShieldEdition WebAPI](SHIELD.md)。

桌面版沿用上游默认配置位置。与官方客户端共存时建议使用单独的 `--profile` 目录，避免共用配置和下载任务。
