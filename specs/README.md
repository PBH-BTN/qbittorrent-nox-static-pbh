# ShieldEdition 需求与规范目录

本目录存放 `qBittorrent-ShieldEdition` 分支的需求目标、协议规范与功能边界说明，独立于上游 `docs/`（文档网站源码）。

## 文档索引

| 文档 | 内容说明 | 当前状态 |
| --- | --- | --- |
| [goal.md](goal.md) | 基础分支需求、构建打包、指纹、反吸血与 API 扩展 | 后端、WebUI 反吸血选项卡（`0001`–`0009`）已完成；`x86_64` 静态产物为 8 补丁基线 |
| [private-protocol.md](private-protocol.md) | `ph_socialext` BEP-10 社交扩展协议与扩展 API 规范 | 后端与 WebUI（`0010`–`0011`）已完成并通过双 LT 调试构建实测与 Code Review |

相关操作指引与本地验证详情见根目录 [SHIELD.md](../SHIELD.md) 与 [packaging/README.md](../packaging/README.md)。
