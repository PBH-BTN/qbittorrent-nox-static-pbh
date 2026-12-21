# 静态产物打包

这些脚本只封装已有的静态 Linux ELF，不编译 qBittorrent、不下载打包工具、不推送镜像。手动与 CI 使用同一接口。LT1/LT2 分别打包，不把不同架构二进制混装。

```bash
bash packaging/package-deb.bash \
  --binary dist/5.1.4/lt2.0/x86_64/qbittorrent-nox \
  --version 5.1.4 --arch x86_64 --libtorrent 2.0 --output dist/packages
```

`package-spk.bash`、`package-fpk.bash`、`package-docker.bash` 参数相同。`--libtorrent` 接受 `1`/`1.2` 或 `2`/`2.0`；包标识为 `qbittorrent-shield-lt1` / `qbittorrent-shield-lt2`。`--output` 是目录，默认 `dist`。文件名为：

```text
qbittorrent-shield-lt2_5.1.4-1_x86_64.deb
qbittorrent-shield-lt2_5.1.4-1_x86_64.spk
qbittorrent-shield-lt2_5.1.4-1_x86_64.fpk
qbittorrent-shield-lt2_5.1.4-1_x86_64.docker.tar
```

`--revision N` 默认 `1`，重发同一上游版本时递增。Synology 要求 `--version` 是纯数字点分版本。输入必须可执行且无 ELF interpreter / shared dependency；校验 ELF machine、32/64 位及大小端，但不能替代目标机 CPU 指令集、内核与 NAS 安装测试。

批量封装：

```bash
bash packaging/package-all.bash \
  --binary dist/5.1.4/lt1.2/x86_64/qbittorrent-nox \
  --version 5.1.4 --arch x86_64 --libtorrent 1.2 --output dist/packages \
  --formats deb,spk,fpk,docker --fnpack /path/to/fnpack
```

默认四种格式都执行。显式请求无架构映射的格式会失败，不会静默跳过；CI 应按下表逐格式选择。每个入口均支持 `--help`。

## 格式支持矩阵

这是明确实现的**封装映射**，不是已经完成全架构或 NAS 实机验证的声明。

| 静态架构 | Debian 架构 | DSM 7+ SPK | fnOS FPK | Docker / Alpine 3.23 |
| --- | --- | --- | --- | --- |
| x86 | i386 | — | — | linux/386 |
| x86_64 | amd64 | x86_64 | x86 | linux/amd64 |
| armhf | — | — | — | linux/arm/v6 |
| armv7 | armhf | — | — | linux/arm/v7 |
| aarch64 | arm64 | armv8 | arm | linux/arm64 |
| s390x | s390x | — | — | linux/s390x |
| powerpc | powerpc | — | — | — |
| ppc64el | ppc64el | — | — | linux/ppc64le |
| mips | mips | — | — | — |
| mipsel | mipsel | — | — | — |
| mips64 | — | — | — | — |
| mips64el | mips64el | — | — | — |
| riscv64 | riscv64 | — | — | — |
| loongarch64 | loong64 | — | — | — |

Debian 的旧架构 / ports 名称不代表当前 Debian stable 支持该 CPU。上游 `armhf` 是 ARMv6 硬浮点，不冒充 Debian 要求 ARMv7 的 `armhf`；也不改名成软浮点 `armel`。大端 MIPS64 不伪造 Debian 映射。DSM 官方存在 ARMv7 家族，但本最小实现未验证该 ABI，暂不发布 ARMv7 SPK。fnOS 官方只定义 x86_64 和 aarch64。Docker 仅选择此基础镜像明确支持的七种平台；不强制 LinuxServer 基础镜像覆盖全部静态目标。

## 工具

通用依赖：Bash 4+、GNU coreutils/tar、gzip、binutils `readelf`；deb 额外需要 `ar`，**不要求宿主安装 dpkg**。SPK 无 SDK 构建依赖。FPK 需要 Python 3（生成原创盾牌 PNG 图标）及官方 fnpack。Docker 需要支持 BuildKit / `--load` 的 Docker，交叉构建需要宿主提前配置对应架构执行能力。

### fnpack 与签名

依据 [官方规范](https://developer.fnnas.com/docs/cli/fnpack)，FPK 始终调用真实 `fnpack build`，不自行拼造 FPK。路径优先级：`--fnpack PATH`、环境变量 `FNPACK`、`FN_PACK`、PATH 中的 `fnpack`。不自动安装或远程执行工具。

官方固定版本 `1.3.4`，下载到独立的 runner 临时目录后先校验 SHA-256，再赋执行权限：

| Linux 打包宿主 | 官方 URL | 下载文件 SHA-256 |
| --- | --- | --- |
| x86_64 | https://static2.fnnas.com/fnpack/fnpack-1.3.4-linux-amd64 | `f1c8579c161b4dea79cbe193343a32a52b238a77312c73ade7672880408a0269` |
| aarch64 | https://static2.fnnas.com/fnpack/fnpack-1.3.4-linux-arm | `443a8020576e415f753f1e9ef672ab168b00c9de8530f50d25fd8707797190ce` |

以上是本次从官方 HTTPS 地址取得文件的摘要，并非独立的官方签名证明。`linux-arm` 已核验是 **ELF64 aarch64**，不是 ARMv7。打包宿主与包内二进制目标可以不同。

默认 `--nosign` **仅生成本地调试包**，不保证 NAS 接受安装，不能作为商店发布包。正式分发先按[官方签名流程](https://developer.fnnas.com/docs/quick-started/app-signing)安全导入开发者证书，再添加 `--fpk-sign`。签名材料不要放入工作区、产物或 CI 日志。本仓库未进行 fnOS / DSM 实机安装验证。

## 服务与数据

- **deb**：独立系统用户、systemd 服务 `qbittorrent-shield-lt1.service` / `qbittorrent-shield-lt2.service`。安装不自动启用或启动服务；管理员使用 `systemctl enable --now qbittorrent-shield-lt2`。配置与默认下载位于 `/var/lib/qbittorrent-shield-lt2/`，升级、卸载及 purge 均不由脚本删除；不删除用户。升级后可 `systemctl restart qbittorrent-shield-lt2`。可用 systemd drop-in 调整参数 / 授权额外目录，默认沙箱禁止写入系统和 home。
- **SPK**：DSM 7+，`conf/privilege` 交给套件中心以专用用户运行。配置、日志、下载使用 `SYNOPKG_PKGVAR`，不放在被升级替换的 target 内。若需要写入其他共享目录，管理员应通过 DSM 系统内部用户权限明确授权，不赋 root 或 `777`。可在包数据目录 `webui-port` 文件中设置另一个非特权端口后重启。
- **FPK**：`config/privilege` 使用 `run-as=package`，配置和日志在 `TRIM_PKGVAR`；`config/resource` 声明专用下载共享目录并让 fnOS 授予包用户访问权。不写破坏性卸载 / 升级钩子；最终数据保留行为还取决于 NAS 管理器及管理员的卸载选择。manifest 默认端口为 8080，关闭固定端口预检，由启动脚本检查实际配置的端口。
- NAS 服务只有在进程仍存活且 WebUI TCP 端口可连接时才返回启动成功；停止使用 TERM 并等待最多 120 秒。PID 必须指向本包二进制才会被操作。
- WebUI 默认 8080。LT1/LT2 可以共存安装，但默认端口相同，不应同时启动；先调整某一实例配置。不会关闭 qBittorrent 登录验证或写入固定密码。首次启动凭据请查应用日志。所有非交互式服务均传入 `--confirm-legal-notice`，部署前请阅读并接受上游法律声明。

## Docker

```bash
bash packaging/package-docker.bash \
  --binary dist/5.1.4/lt2.0/x86_64/qbittorrent-nox \
  --version 5.1.4 --arch x86_64 --libtorrent 2.0 --output dist/packages
docker load -i dist/packages/qbittorrent-shield-lt2_5.1.4-1_x86_64.docker.tar
docker run -d --name qb-shield \
  -e PUID=1000 -e PGID=1000 -e UMASK=002 \
  -v /srv/qb-shield/config:/config -v /srv/downloads:/downloads \
  -p 8080:8080 -p 6881:6881 -p 6881:6881/udp \
  qbittorrent-shield:lt2-5.1.4-1-x86_64
```

默认构建并加载到本地 Docker，再 `docker save` 归档；CI 上传归档即可，绝不自动 publish。加 `--load` 只保留本地镜像，不输出归档。`--docker-base` 可替换兼容 Alpine / apk 的基础镜像或固定镜像 digest，不扩展架构支持矩阵。

参考 LinuxServer 的 PUID/PGID、`/config`、`/downloads` 约定，但不复刻其完整 s6 功能。入口只在初始化时作为 root 创建并 chown 挂载根目录，随后 `su-exec` 为非零 UID/GID，qBittorrent 是低权限 PID 1，直接接收停止信号。不递归 chown 已有数据；修改 PUID/PGID 后由管理员先调整旧配置 / 下载权限。支持 `--user UID:GID`，此时挂载需预先可写。

`WEBUI_PORT` 可改容器内端口；需同步调整 `-p`。附加 qBittorrent CLI 参数可放镜像名之后。升级替换容器时保留两个挂载。默认监听端口不能与另一个实例冲突。

## 聚焦验证

`tests/probe.c` 是**测试专用静态 ELF**，能记录实际 UID/GID、监听 HTTP 并响应 TERM，不冒充真实 qBittorrent：

```bash
RUN_DOCKER=1 bash packaging/tests/smoke.bash "$ARTIFACT_DIRECTORY" "$FNPACK"
shellcheck -x packaging/*.bash packaging/*.sh packaging/tests/*.bash
shfmt -s -bn -ci -sr -i 0 -d packaging/*.bash packaging/*.sh packaging/tests/*.bash
```

smoke 当前在 x86_64 宿主运行，每条关键命令打印 `COMMAND` 和 `EXIT`。它真实制作并解包 deb/SPK/FPK，核验二进制一致性、权限声明、manifest、NAS 启停与持久文件；设置 `RUN_DOCKER=1` 时额外在 Debian 容器安装、重装、移除 deb 并检查数据保留，构建/导出 Docker，运行并核验低权限 UID/GID、HTTP、重启数据和 TERM 停止。未提供 fnpack 时仅跳过 FPK；不启用 Docker 时不执行容器检查。未覆盖 NAS 实机安装、真实 qBittorrent 下载行为、跨架构运行或可信签名安装。

格式依据：[Synology INFO](https://help.synology.com/developer-guide/synology_package/INFO.html)、[Synology 权限](https://help.synology.com/developer-guide/privilege/privilege_config.html)、[Synology 架构](https://help.synology.com/developer-guide/appendix/platarchs.html)、[fnOS 应用架构](https://developer.fnnas.com/docs/core-concepts/framework)、[fnOS 资源](https://developer.fnnas.com/docs/core-concepts/resource)。实现参考只读的 `linuxserver/docker-qbittorrent` 及 `SynoCommunity/spksrc` 中 qbittorrent 服务和包数据目录约定。
