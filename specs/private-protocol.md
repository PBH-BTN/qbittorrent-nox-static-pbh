# 私有扩展协议规范（`ph_socialext`）

> 状态：**后端与 WebUI 已实现并完成双 LT（1.2 / 2.0）调试构建实测**（`0010`、`0011` 补丁）；`dist/` 静态产物待下一阶段统一重编。实现原则：相关协议逻辑注册在内置 `libtorrent` 插件（`NativeTorrentExtension`）中，不新增动态插件框架。

## 1. 协议概述

- **扩展协议名称**：`ph_socialext`（基于 BEP-10 扩展协议声明）
- **用途**：在双方均于扩展握手中声明支持 `ph_socialext` 的 BitTorrent Peer 之间交换社交识别信息。

## 2. 扩展消息格式（`ph_socialext_social_message`）

扩展握手完成后互相交换以下消息（线上实际以 bencoded 形式传输；下方以 JSON 表达结构，原草稿第 1 行缺少逗号已补正）：

```json
{
  "_v": 1,
  "p": [
    {
      "t": "",
      "i": {}
    }
  ]
}
```

- `_v`：协议版本号，当前固定为 `1`。
- `p`：扩展提供器（provider）列表，可包含一个或多个条目，每个条目必须包含：
  - `t`（字符串）：扩展提供器类型名称。
  - `i`（对象）：传递给对应扩展提供器识别处理的身份数据。

## 3. `/api/v2/sync/torrentPeers` 响应扩展

双方交换成功后，将收到的对端信息作为 JSON 对象写入 `/api/v2/sync/torrentPeers` 每个 Peer 条目的 `ext_se_socialext_info` 字段，供外部程序读取。

## 4. 内置扩展提供器与 WebUI 展示要求

`qBittorrent-ShieldEdition` 需内置支持以下两类扩展提供器，并在 WebUI 的用户（Peer）列表中作为单独列显示（**WebUI 必须将对端发来的全部数据视为不可信输入，禁止直接拼装 HTML**）：

1. **`email`**
   ```json
   {
     "t": "email",
     "i": {
       "addresses": "张三 <aa@xx.com>, bb@yy.com, \"李四\" <cc@zz.com>"
     }
   }
   ```
   - `addresses` 为 RFC 5322 格式邮箱列表字符串。

2. **`name`**
   ```json
   {
     "t": "name",
     "i": {
       "name": "name here"
     }
   }
   ```

3. **未知提供器兜底展示**
   - 当包含 WebUI 无法解析的提供器类型时，在对应 Peer 行展示一个 WebUI 图标；点击后打开详情模态框，展示全部可识别项（解析后展示）以及不可识别项（按格式化 JSON 原样安全展示）。

## 5. Web API 扩展

新增以下两个端点，用于外部程序动态注册/注销本端广播的扩展提供器；**`providers` 列表更新后，应向所有当前支持 `ph_socialext` 扩展的已连接 Peer 重新广播更新**。

### `POST /api/v2_ext/socialext/registerProviders`
```json
{
  "providers": [
    {
      "type": "xx",
      "identity": {}
    }
  ]
}
```

### `POST /api/v2_ext/socialext/unregisterProviders`
```json
{
  "providers": ["type1", "type2"]
}
```

---

## 6. 已定设计与实现约定

1. **传输与编码约定**：
   - BEP-10 扩展握手字典 `m` 中注册键名固定为 `"ph_socialext"`，本地消息 ID 为 `42`（避开 libtorrent 内置扩展 ID）；出站消息使用对端协商的 ID 发送。
   - 仅在 `packet_finished()` 为真且报文完整时解码；单条 bencode 载荷上限 `65536` 字节（64 KiB），bdecode 嵌套深度上限 `8`，超过或 `_v != 1` / 非法 `p` / 空 `t` / 非字典 `i` 时安全忽略，不断连、不覆写既有有效数据。
   - `bencode -> JSON` 映射：dict 转为 `QJsonObject`，list 转为 `QJsonArray`，整数按文本解析为 `qint64`（兼容 LT1 `INT64_MIN` 边界），字符串按 UTF-8 解码为 `QString`。
   - `JSON -> bencode` 映射：`bool` 转为整数 `0`/`1`，仅接受无损 `int64` 数值，拒绝 `null`、小数与超范围数字。
2. **API 路由、限流与持久化**：
   - `/api/v2_ext/socialext/{registerProviders,unregisterProviders}` 仅接受 `POST` 及 `application/json` 请求体，并复用 qBittorrent WebUI 现有登录会话 / API Key / 白名单 / Host 校验与 CSRF 防护；`/api/v2/socialext/*` 与 `/api/v2_ext/app/*` 均隔离返回 `404`。
   - HTTP 请求体上限 `262144` 字节（256 KiB），单次 `providers` 上限 `256` 项；超限或结构非法直接返回 HTTP `400`。
   - 已注册 `providers` 按 `type` 幂等覆盖并保存在当前 session 内存中（不持久化到配置文件），编码校验在 `m_socialExtMutex` 外完成并通过版本号原子更新。
3. **连接保护与隐私边界**：
   - 对端重复发送或交替 ID 的 BEP-10 扩展握手不重置已发送版本号，且发送前检查 `used_send_buffer` 队列上限（`262144` 字节），防止慢读对端放大排队内存。
   - 开启匿名模式、私有种子（PT）或种子尚未取得有效元数据（`!torrentInfo->is_valid()`）时，一律禁用 `ph_socialext` 握手广播与载荷收发（不受反吸血“忽略私有种子”开关影响）。状态由匿名切回正常且具备公开元数据时，在保留既有 `ut_metadata`/`ut_pex`/`metadata_size` 的前提下补发完整扩展握手并在同连接交换；磁链获取元数据后由上游 `on_state()` 暂停并经 `reloadTorrent` 重连时，自动同步新的 `ShieldTorrentState` 并重新协商。
4. **WebUI 展示与交付**：
   - Peer 列表新增 `Email`（邮箱）、`Social Name`（社交名称）与 `Extensions`（扩展信息）三列；含未知或格式异常提供器时展示图标按钮，点击打开详情模态框分别渲染已识别项与格式化 JSON 原文，全链路仅使用 `textContent` / `.value` 安全 DOM 操作，禁止 `innerHTML`。
