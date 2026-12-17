# 变更清单（docs/CHANGES.md）

基线：`Sing-Box-Plus v4.8.0`（单文件 1309 行，服务器 `/root/sing-box-plus.sh`，md5 `4c0b16179cc188b1ccdb3a1de804944d`）
重构产物：`sing-box-pro.sh`（v4.8.0-pro.1）

## 文件总览

| 文件 | 类型 | 说明 |
|---|---|---|
| `sing-box-pro.sh` | 重构 | 主管理脚本，原 1309 行 → 1388 行 |
| `install.sh` | 新增 | 一键入口：拉取主脚本并执行 |
| `README.md` | 新增 | 部署说明、菜单、依赖版本、排错 |
| `docs/MIRROR.md` | 新增 | 必需镜像资产清单（Release tag / 资产名） |
| `docs/CHANGES.md` | 新增 | 本文件 |
| `bin/.gitkeep` | 新增 | jq 静态兜底的 raw 目录占位 |
| `mirror/warp/.gitkeep` | 新增 | warp 安装包镜像目录占位 |

## 1. `sing-box-pro.sh` —— 头部与全局地址块

- 文件头：`Sing-Box-Plus / v4.8.0 / author Alvin9999 / 原 Repo` → `Sing-Box-Pro / v4.8.0-pro.1 / 本仓库地址`。
- `set -Eeuo pipefail` 之后新增「仓库与资源地址（唯一来源）」配置块：
  `SBP_REPO_OWNER` / `SBP_REPO_NAME` / `SBP_BRANCH` → 派生
  `SBP_REPO_URL`、`SBP_RAW_BASE`、`SBP_API_BASE`、`SBP_REL_BASE`，以及各依赖 tag
  （`SBP_TAG_SINGBOX=v1.13.7`、`SBP_TAG_JQ=jq-1.7.1`、`SBP_TAG_WGCF=wgcf`、`SBP_TAG_WARP=warp`）。
- 新增 `sbp_hint_mirror()`：下载失败时打印真实期望 URL + 应放位置，替代原来「静默失败」。

## 2. 依赖下载地址替换（逐个）

| 位置 | 改前 | 改后 |
|---|---|---|
| `ensure_jq_static()` | `github.com/jqlang/jq/releases/latest/download/...` + `github.com/stedolan/jq/...jq-1.6...` | `SBP_REL_BASE/jq-1.7.1/jq-linux-<arch>`，兜底 `SBP_RAW_BASE/bin/jq-linux-<arch>` |
| `install_singbox_binary()` | `api.github.com/repos/SagerNet/sing-box/releases/tags/v1.13.7` | `SBP_API_BASE/releases/tags/${SBP_TAG_SINGBOX}` |
| `install_singbox_binary()` | 仅 API 取资产 | 新增固定命名兜底：`SBP_REL_BASE/<tag>/sing-box-<ver>-linux-<arch>.<ext>`（tar.gz/tar.xz/zip 依次探测），API 被限流或仓库私有也能装 |
| `install_singbox()` | `local repo="SagerNet/sing-box"`、`api.github.com/repos/${repo}/...` | `repo=${SBP_REPO_SLUG}`、`SBP_API_BASE/releases/{latest,tags/<tag>}`、全部 releases 兜底同改；资产正则为空时同上走固定命名兜底 |
| `install_wgcf_disabled()` | `api.github.com/repos/ViRb3/wgcf/releases/latest` | `SBP_API_BASE/releases/tags/wgcf` + 兜底 `SBP_REL_BASE/wgcf/wgcf_linux_<arch>` |

## 3. WARP 依赖源替换

`install_warpcli()`：

- 改前：`pkg.cloudflareclient.com` 的 GPG key → 写 `/etc/apt/sources.list.d/cloudflare-client.list`；yum 写 `/etc/yum.repos.d/cloudflare-warp.repo`，再 `apt-get/dnf install cloudflare-warp`。
- 改后：从 `SBP_REL_BASE/warp/cloudflare-warp_<arch>.deb|.rpm` 下载后 `dpkg -i` / `rpm -Uvh --replacepkgs`；**不再添加任何第三方 apt/yum 源**，临时目录用完即删。

`ensure_warpcli_proxy()` 出网自检：

- 改前：`curl --proxy socks5://... https://cloudflare.com/cdn-cgi/trace | grep warp=on`。
- 改后：三级判定 ① SOCKS5 经 `SBP_RAW_BASE/README.md` 取 HTTP 状态码（`000`=不通，2xx/4xx 均算链路通）② `warp-cli status` 含 Connected ③ 可选 `SBP_WARP_TRACE_URL` 深检（默认空，不访问任何外部地址）。

## 4. 公网 IP 获取（去掉全部第三方回显服务）

| 函数 | 改前 | 改后 |
|---|---|---|
| `get_ip4()` | `ipv4.icanhazip.com` → `ifconfig.me` → `ip.sb` | `ip -4 route get 1.1.1.1` 取 `src`；兜底 `hostname -I` 过滤私网/回环；可用 `SBP_PUBLIC_IP` 覆盖 |
| `get_ip6()` | `ipv6.icanhazip.com` → `ifconfig.me` → `ip.sb` | `ip -6 route get 2606:4700:4700::1111` 取 `src`；可用 `SBP_PUBLIC_IP6` 覆盖 |

副产品：分享链接里的 IP 不再依赖外网服务可用性，离线/受限网络也能打印。

## 5. 包管理器逻辑

`sbp_pm_refresh()`（apt 分支）：

- `curl -6 -fsS https://deb.debian.org` 探 IPv6 → 改为本机判断 `ip -6 addr show scope global | grep inet6`。
- bullseye security 行的修正正则里硬编码的 `security\.debian\.org` → 改为 `(deb\s+https?://[^ ]*)` 通用前缀匹配，正则中不再出现主机名。

## 6. 品牌与界面

- `SCRIPT_NAME`：`Sing-Box-Plus 管理脚本` → `Sing-Box-Pro 管理脚本`；`SCRIPT_VERSION`：`v4.8.0` → `v4.8.0-pro.1`。
- `banner()`：更新地址行改为 `${SBP_REPO_URL}`。
- 其余菜单项、编号、文案、`REALITY_SERVERS` 伪装域名池、20 个 inbounds 的 JSON 生成逻辑、端口轮换、BBR、卸载流程**保持与 v4.8.0 完全一致**（行为等价重构，不引入新功能）。

## 7. 未改动项（明确说明）

| 项 | 说明 |
|---|---|
| `config.json` 内 DNS `1.1.1.1` / `8.8.8.8`、`path:/dns-query` | 属于协议参数（IP + 路径，非资源 URL），且是翻墙链路自身的 DNS，替换会破坏解析。如需换成自建 DoH，改 `write_config()` 里 `dns.servers` 即可。 |
| `REALITY_SERVERS` 伪装域名（microsoft/apple/yahoo…） | 是 REALITY 握手伪装目标，不是下载/仓库地址。 |
| `/var/lib/sing-box-plus` 目录名与 `SBP_*` 变量前缀 | 保留原名以兼容服务器上已有安装与哨兵文件 `.deps_ok`，改名会导致重复装依赖。 |
| `stty erase ^H`、`set -Eeuo pipefail` 等 | 原样保留。 |

## 8. 验证记录

| 项 | 结果 |
|---|---|
| 本地 `bash -n`（Git Bash 5.x） | 通过（exit 0） |
| 服务器 `bash -n`（Ubuntu 22.04 bash 5.1） | 通过 |
| 全文第三方 URL 残留扫描 | 0 处（仅剩 `tulkun001/Sing-Box-Pro` 派生的 3 条基址与 1 条注释） |
| 行数 | 1309 → 1479（+170 行：地址块、私有仓库通道、兜底、提示函数） |

## 9. 私有仓库（Private）下载通道

排查发现目标仓库可见性为 **Private**：`raw.githubusercontent.com` 与 `releases/download` 的匿名请求返回 `HTTP 404`（实测 14 字节 `404: Not Found`），原方案的所有直链都会失败。因此追加一层"令牌代下载"，**不改任何资源地址，只增加取数通道**。

新增函数（`sing-box-pro.sh` 顶部，`dl()` 之后）：

| 函数 | 作用 |
|---|---|
| `sbp_gh_token()` | 按 `SBP_GH_TOKEN` → `/opt/sing-box/gh_token` → `${SBP_ROOT}/gh_token` 顺序取令牌；无令牌返回空串 |
| `sbp_api_get <path>` | GET `api.github.com/repos/<slug><path>`，有令牌则带 `Authorization: Bearer`，无令牌匿名请求 |
| `sbp_head_ok <url>` | 资产可达性探测（私有仓库带令牌），替代原来的裸 `curl -fsI` |
| `sbp_fetch <url> <out>` | **先匿名直链**；失败且有令牌时：`raw…` → `contents API`（`Accept: application/vnd.github.raw`）；`github.com/…/releases/download/<tag>/<asset>` → 查 `releases/tags/<tag>` 取 `assets[].id` → `releases/assets/<id>`（`Accept: application/octet-stream`） |

调用点替换（全部由 `dl`/裸 `curl` 改为上面的封装）：

| 位置 | 改前 | 改后 |
|---|---|---|
| `ensure_jq_static()` | `dl "$url"` / `dl "$alt"` | `sbp_fetch` ×2 |
| `install_singbox_binary()` | `curl -fsSL "${SBP_API_BASE}/releases/tags/…"`、`curl -fsI` 探测、`with_retry 3 dl` | `sbp_api_get`、`sbp_head_ok`、`with_retry 3 sbp_fetch` |
| `install_wgcf_disabled()` | `curl -fsSL "${SBP_API_BASE}/releases/tags/…"`、`curl -fsSL "$url" -o` | `sbp_api_get`、`sbp_fetch` |
| `install_warpcli()` | `dl … .deb` / `dl … .rpm` | `sbp_fetch` ×2 |
| `install_singbox()` | `rel_url="${SBP_API_BASE}/…"` + 裸 `curl`、`curl -fsI`、`curl -fL -o "$pkg"` | `rel_path="/releases/…"` + `sbp_api_get`、`sbp_head_ok`、`with_retry 3 sbp_fetch` |
| `ensure_warpcli_proxy()` | 探针判定注释 | 明确 `000`=不通，`401/404`（私有仓库）也算链路通 |

`install.sh` 同步改造：新增 `gh_token()` 与 `fetch()`，curl 与 wget 两条路径都支持带令牌走 API，失败时打印令牌配置指引。

**仓库转 Public 后的行为**：令牌文件可删，匿名直链自动生效，脚本无需改动。

**实测**（服务器 67.216.196.244 直连 GitHub）：

| 测试 | 结果 |
|---|---|
| `curl -H "Accept: application/vnd.github.raw" api…/contents/install.sh?ref=main` | `HTTP 200`，1332 字节，内容正确 |
| `curl https://raw.githubusercontent.com/…/main/install.sh`（匿名） | `HTTP 404`（确认私有） |
| `api…/releases`（带令牌） | `HTTP 200`，`[]`（尚未上传 Release 资产） |
| `bash -n` 本地 / 服务器 | 均 exit 0，服务器侧 sha256 与本地一致 |
| 行数 | 1388 → 1479（+91 行） |

## 10. 镜像资产落地（4 个 Release）

已把 4 组上游资产镜像进本仓库，脚本的二进制模式与 WARP 安装现在都有真实来源：

| Release tag | 资产数 | 上游来源 |
|---|---|---|
| `v1.13.7` | 4（amd64/arm64/armv7/386 tar.gz） | SagerNet/sing-box v1.13.7 |
| `jq-1.7.1` | 4（armv7 用上游 armhf，386 用 i386，已改名） | jqlang/jq 1.7.1 |
| `wgcf` | 4 | ViRb3/wgcf v2.3.1 |
| `warp` | 4（deb×2 + rpm×2，el10 构建） | pkg.cloudflareclient.com 2026.8.2115.0 |

同步修了 `sbp_head_ok()`：私有仓库下 `github.com/.../releases/download/...` 的 HEAD 恒失败，
改为先试匿名 HEAD，失败后查 `releases/tags/<tag>` 的资产清单判存在性（raw 用 `contents` API 的 `-r 0-0` range 请求）。

**端到端实测**（服务器 + 私有仓库 + 令牌）：

| 测试 | 结果 |
|---|---|
| 匿名 raw 拉 README.md | 失败（符合私有仓库预期） |
| `sbp_fetch` 取 `sing-box-1.13.7-linux-amd64.tar.gz` | 23,458,437 B，解包后 `sing-box version 1.13.7` / go1.25.8 linux/amd64 |
| `sbp_head_ok` 探测 Release 资产 | 通过 |
| `sbp_fetch` 取 `jq-linux-amd64` | `jq-1.7.1` |
| `sbp_fetch` 取 `cloudflare-warp_amd64.deb` | 74,937,866 B，`Package: cloudflare-warp / Version: 2026.8.2115.0` |
| `sbp_api_get "/releases"` | 返回 4 个 tag |

**上传通道的坑（已绕过，留档）**：`uploads.github.com` 在本机出口上用
`curl --data-binary` + `Content-Type: application/octet-stream` 会被判 `400 Multipart form data required`，
改用 `-F` multipart 又报 `422 Bad Size`；最终用 `tools/gh-upload.py`（Python 直发 raw body）稳定 201。
`tools/mirror-upload.sh` 已封装「下载 → 校验 → 建 tag → 上传 → 回读」全流程，可重跑。
## 11. 仓库转为 Public 后的验证

仓库已从 Private 切到 **Public**（`private=false visibility=public default_branch=main`），
因此不再需要任何令牌，脚本走匿名直链。**代码未改一行**，只更新文档口径——私有令牌通道保留为兜底，
公开状态下不会被触发。

匿名实测（服务器上，`/opt/sing-box/gh_token` 已临时移走）：

| 测试 | 结果 |
|---|---|
| `raw.githubusercontent.com` 取 README / sing-box-pro.sh / install.sh / docs 两篇 | 全部 `HTTP 200` |
| `api.github.com/repos/tulkun001/Sing-Box-Pro` | `HTTP 200`，`private=false visibility=public` |
| 16 个 Release 资产逐个匿名 HEAD | `Content-Length` 与 API 报告的 size **全部一致**，不一致 0 项 |
| 匿名全量下载 sing-box amd64 / jq amd64 / wgcf amd64 / warp deb | 全部 `HTTP 200`，大小正确；类型分别确认为 gzip / ELF x86-64 / ELF Go / Debian 包，`dpkg-deb` 读到 `cloudflare-warp 2026.8.2115.0` |
| `sbp_fetch` 在无令牌环境下取 sing-box | 走匿名直链成功，`sbp_head_ok` 匿名 HEAD 通过 |
| `tar -tzf` 内容 | 含 `sing-box`、`libcronet.so`、`LICENSE` |

`tools/verify-public.sh` 固化了以上验证，可随时复跑。
## 12. 仓库转回 Private

为保持与部署环境一致，仓库已重新切回 **Private**（`private=true visibility=private`）。
**代码依旧未改**——第 9 节的令牌通道本来就保留着，此时自动接管：

实测（服务器上，令牌装在 `/opt/sing-box/gh_token`）：

| 测试 | 结果 |
|---|---|
| 匿名 `raw.githubusercontent.com/.../README.md` | `HTTP 404`（私有仓库预期） |
| 匿名 `releases/download/v1.13.7/sing-box-...tar.gz` | `HTTP 404` |
| 带令牌 `api.github.com/repos/...` | `HTTP 200` |
| 带令牌 `contents/README.md?ref=main` + `Accept: application/vnd.github.raw` | `HTTP 200` |
| `sbp_fetch` 取 sing-box amd64 | 23,458,437 B，解包后 `sing-box version 1.13.7` |
| `sbp_head_ok` 探测 Release 资产 | 通过（走 `releases/tags/<tag>` 资产清单） |
| `sbp_fetch` 取 `jq-linux-amd64` | `jq-1.7.1` |
| `sbp_fetch` 取 `cloudflare-warp_amd64.deb` | 74,937,866 B，`Version: 2026.8.2115.0` |
| `sbp_api_get "/releases"` | 4 个 tag |

README 与 MIRROR 的可见性口径同步改回 Private，一键安装命令改为带令牌的 API 形式；
`tools/verify-fetch.sh` 在无令牌文件时自动降级为匿名模式，Public / Private 两种状态都能跑。
## 13. 仓库再次转为 Public

仓库切回 **Public**（`private=false visibility=public`）。**代码依旧未改**，README 里的令牌前置说明撤销，
一键安装恢复为匿名 `curl`；令牌通道降级为"改回 Private 时的兜底"，公开状态下不会被触发。

| 测试 | 结果 |
|---|---|
| 匿名 `api.github.com/repos/tulkun001/Sing-Box-Pro` | `HTTP 200`，`private=false visibility=public` |
| 匿名 `contents/<file>?ref=main` + `Accept: application/vnd.github.raw`（README / install.sh / sing-box-pro.sh / MIRROR / CHANGES） | 全部 `HTTP 200`（7589 / 2997 / 62509 / 4597 / 13756 B） |
| **16 个 Release 资产逐个匿名 HEAD** | 全部 `HTTP 302` → `release-assets.githubusercontent.com`（带 SAS 签名，即匿名有权下载）；私有状态下这些请求会返回 `404` |
| 302 落地地址抽查 `jq-linux-amd64` | `Location: https://release-assets.githubusercontent.com/github-production-release-asset/...` |

说明：本次验证在客户端执行，未走 `sbp_fetch` 函数；`github.com:443` 直连在本机会间歇超时（`curl: (28)`），
失败项经 `socks5h://127.0.0.1:10808` 代理重试后全部 `302`，属网络抖动而非权限问题。

README 的「🔑 访问令牌（仓库为 Private，必读）」整节替换为一键安装后的单段引注：
"本仓库为 Public，安装与下载都不需要任何令牌；令牌通道只在改回 Private 时生效"。

## 13. v4.8.1-pro.1：修复 8 个已知缺陷

对应 README「✅ v4.8.1 修复记录」。全部为缺陷修复，不改变节点数量、端口分配策略与配置结构。

1. **端口去重失效**：`gen_port()` 不再通过命令替换取返回值。命令替换在子 shell 中执行，`PORTS+=` 会随子 shell 销毁而丢失，去重表形同虚设。现改为写入全局 `GEN_PORT`、在父 shell 追加 `PORTS`；`save_all_ports()` 用单层循环对 20 个变量逐个补值。
2. **部署失败静默成功**：菜单 `1)` 原为 `set +e` + 逐步 `|| true`，前面失败仍会打印 20 条链接。现改为逐级校验：`install_singbox` / `write_config` / `write_systemd` 失败即 `die`；追加 `sing-box check -c` 与 `systemctl is-active`，全部通过才打印「部署完成」。
3. **敏感文件权限**：新增 `harden_perm()`（`/opt/sing-box` 与 `cert/` 置 700，`*.env` / `config.json` / `*.pem` 置 600），`ensure_dirs()` 同时收紧目录；`save_creds()`、`write_config()` 末尾自动调用。
4. **证书生成兼容**：`mk_cert()` 用临时 `openssl.cnf` + `-config` 表达 SAN，兼容 openssl 1.0.2（CentOS 7）；生成失败或指纹为空时 `err` 报错并返回非零，不再静默产出空 `CRT_SHA256`。
5. **WARP 可安装性预检**：新增 `precheck_warp_support()`，无 apt / yum / dnf 时自动 `ENABLE_WARP=false` 并 `save_env`，避免写出依赖 WARP 的出站却装不上客户端；菜单 1) 在 `ensure_warpcli_proxy` 之前调用。
6. **架构回落**：`arch_map()` 未命中时 `err` + `return 1`，不再静默回落 `amd64`；`install_wgcf_disabled()` 的 `case` 兜底同步改为报错。
7. **NAT 地址误判**：`get_ip4()` 对 10 / 172.16-31 / 192.168 / 169.254 / 127 段向 stderr 告警并提示设置 `SBP_PUBLIC_IP`；告警走 stderr，不污染命令替换的返回值。
8. **防火墙只增不减**：抽出 `fw_rules()` 统一生成 24 条 `port/proto`；新增 `close_firewall_ports()`，`rotate_ports()` 在清空端口前用 `mapfile` 记录旧规则，写入新配置后回收（ufw `delete allow` / firewalld `--remove-port` / iptables `-D`）。

验证：`bash -n` 语法检查通过；离线用例 23 项全绿（`gen_port` 100 轮 ×20 端口无重复、`arch_map` 未知架构非零退出且不回落、`get_ip4` 内网告警走 stderr、`fw_rules` 24 条、菜单 1) 无 `set +e`、`harden_perm` 调用点齐全、`mk_cert` 生成含 SAN 的自签证书等）。未在真实 VPS 上执行部署。

## 14. v4.8.4-pro.1：协议开关、安全配置解析与安装链加固（2026-12-17）

按影响与紧急程度完成本轮优化：

### P0：正确性与安全

- **协议开关生效**：`ENABLE_VLESS_REALITY`、`ENABLE_VLESS_GRPCR`、`ENABLE_TROJAN_REALITY`、`ENABLE_HYSTERIA2`、`ENABLE_VMESS_WS`、`ENABLE_HY2_OBFS`、`ENABLE_SS2022`、`ENABLE_SS`、`ENABLE_TUIC`、`ENABLE_ANYTLS` 现在同时控制 `write_config()` 的 inbound、WARP 副本、`fw_rules()` 防火墙端口、`write_systemd()` 的 WARP 依赖、`print_links_grouped()` 的分享链接与节点计数。关闭的协议不再生成无效节点或暴露端口。
- **配置解析安全**：`safe_source_env()` 改为白名单 `KEY=VALUE` 解析，不再 `source` 环境/凭据/端口文件；非法格式、未知键、任意命令注入直接拒绝。已用 `EVIL=$(touch ...)` 注入用例验证无命令执行。
- **WARP 与公网地址失败处理**：WARP proxy 模式/连接失败不再被静默忽略，探针失败会断开；`get_ip4()` 不再把 `127.0.0.1` 写入分享链接，NAT/容器地址直接提示设置 `SBP_PUBLIC_IP`。
- **卸载与令牌安全**：`uninstall_all()` 对 `SB_DIR`、`SBP_ROOT` 做路径规范化并限制在 `/opt/*`、`/var/lib/*`，防止误删；`install.sh` 的 Private fallback 使用临时 curl config 传递 Authorization，令牌不进入命令行，失败也清理临时文件。

### P1：安装与可维护性

- `install_singbox_binary()` 修正 `latest` API 路径、提取 `.tag_name` 生成正确资产地址，增加解压失败清理、安装后自检；`armv6l` 不再错误回落到 `armv7`，未知架构直接报错。
- `enable_bbr()` 先检查内核可用拥塞控制，再写入并验证当前值，失败时给出明确提示。
- `menu 1)` 先 `load_env` 再执行 WARP 预检；`write_config()` 的 WARP 自动降级仍保留 `WARP_AUTO_DISABLED` 恢复机制。
- README 增加协议开关与配置路径说明，脚本头部/README 版本统一为 `v4.8.4-pro.1`。

### 验证

- `bash -n sing-box-pro.sh`、`bash -n install.sh`：通过。
- WSL + jq 1.7.1 离线 harness：关闭 `ENABLE_VLESS_REALITY` / `ENABLE_TUIC`、关闭 WARP 时生成 8 个 inbound 和 8 条分享链接；开启 WARP 时生成对应 16 个节点及 `route` 中 `warp` 组。
- `fw_rules()` 在协议关闭时不再输出对应端口；`safe_source_env()` 注入用例被拒绝且未创建目标文件。
- 本轮为离线静态/模拟验证，未在真实 VPS 上重启生产服务。
