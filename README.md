# Sing-Box-Pro

Sing-Box 一键管理脚本（20 节点：直连 10 + WARP 10），由 Sing-Box-Plus v4.8.0 行为等价重构而来。
**所有外部资源地址（下载地址、API 端点、依赖仓库、安装包源）统一指向本仓库。**

- 仓库：<https://github.com/tulkun001/Sing-Box-Pro>
- 主脚本：`sing-box-pro.sh`
- 一键入口：`install.sh`
- 镜像资产清单：`docs/MIRROR.md`
- 变更说明：`docs/CHANGES.md`

## 仓库可见性与访问令牌（重要）

本仓库当前为 **Private（私有）**。GitHub 的 `raw.githubusercontent.com` 与 `releases/download` 对私有仓库的**匿名请求一律返回 404**，因此服务器上直接 `curl` 会失败。

脚本已内置两种下载通道，按顺序自动尝试：

1. **匿名直链**：`raw.githubusercontent.com` / `github.com/.../releases/download`（仓库转 Public 后立即可用，无需任何配置）；
2. **GitHub API + Token**：直链失败且本机存在令牌时，自动改用 `api.github.com/repos/.../contents`（`Accept: application/vnd.github.raw`）与 `releases/assets/<id>` 下载。

令牌读取位置（按优先级，取到第一个非空即可）：

```bash
SBP_GH_TOKEN                     # 环境变量，临时用：SBP_GH_TOKEN=gho_xxx bash sing-box-pro.sh
/opt/sing-box/gh_token           # 推荐：长期安装时放这里
/var/lib/sing-box-plus/gh_token  # 备选（$SBP_ROOT 下）
```

只读令牌即可（`Fine-grained token` 勾选本仓库 `Contents: Read`），写入后收紧权限：

```bash
install -d -m 700 /opt/sing-box
printf '%s' 'gho_xxxxxxxx' > /opt/sing-box/gh_token && chmod 600 /opt/sing-box/gh_token
```

> 仓库转 Public 后无需任何令牌，把上述文件删掉即可。

## 一键安装

私有仓库需带令牌拉取入口脚本：

```bash
TOKEN='gho_xxxxxxxx'; \
curl -fsSL -H "Authorization: Bearer ${TOKEN}" \
  -H "Accept: application/vnd.github.raw" \
  -o install.sh \
  "https://api.github.com/repos/tulkun001/Sing-Box-Pro/contents/install.sh?ref=main" && \
SBP_GH_TOKEN="${TOKEN}" bash install.sh
```

仓库为 Public 时用简版：

```bash
curl -fsSL -o install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh && bash install.sh
```

或

```bash
wget -O install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh && bash install.sh
```

装完后可反复进入管理菜单：

```bash
bash sing-box-pro.sh
```

## 功能菜单

```
🚀 Sing-Box-Pro 管理脚本 v4.8.0-pro.1 🚀
脚本更新地址: https://github.com/tulkun001/Sing-Box-Pro
=============================================================
  1) 安装/部署（20 节点）
  2) 查看分享链接（IPv4）
  6) 查看分享链接（IPv6）
  3) 重启服务
  4) 一键更换所有端口
  5) 一键开启 BBR
  8) 卸载
  0) 退出
```

## 部署的 20 个节点

直连 10：VLESS Reality（Vision）/ VLESS gRPC Reality / Trojan Reality / VMess WS /
Hysteria2 / Hysteria2+OBFS(salamander) / Shadowsocks 2022(blake3-aes-256-gcm) /
Shadowsocks(aes-256-gcm) / TUIC v5 / AnyTLS

WARP 10：同上 10 种，出站走 Cloudflare WARP（`warp-cli` proxy 模式，本地
`socks5://127.0.0.1:40000`）。

## 依赖版本

| 依赖 | 版本 / tag | 来源 |
|---|---|---|
| sing-box | `v1.13.7` | 本仓库 Release tag `v1.13.7` |
| jq（静态兜底） | `jq-1.7.1` | 本仓库 Release tag `jq-1.7.1` / raw `bin/` |
| wgcf（历史兼容） | `wgcf` | 本仓库 Release tag `wgcf` |
| cloudflare-warp | `warp` | 本仓库 Release tag `warp`（.deb / .rpm） |

可用环境变量覆盖：

```bash
SINGBOX_TAG=v1.13.7 bash sing-box-pro.sh     # 换 sing-box 版本
SBP_REPO_OWNER=xxx SBP_REPO_NAME=yyy SBP_BRANCH=main bash sing-box-pro.sh   # 换仓库
SBP_SKIP_DEPS=1 / SBP_FORCE_DEPS=1 / SBP_BIN_ONLY=1 / SBP_SOFT=1            # 依赖策略
SBP_PUBLIC_IP=1.2.3.4 / SBP_PUBLIC_IP6=2001:db8::1                          # 覆盖分享链接里的 IP
SBP_WARP_TRACE_URL=...                                                      # 可选 WARP 深检
```

## 文件与目录（部署后）

| 路径 | 说明 |
|---|---|
| `/usr/local/bin/sing-box` | sing-box 二进制 |
| `/opt/sing-box/config.json` | 主配置（自动生成） |
| `/opt/sing-box/data/` | sing-box 数据目录 |
| `/opt/sing-box/cert/{fullchain.pem,key.pem}` | 自签证书 |
| `/opt/sing-box/ports.env` | 20 个端口持久化 |
| `/opt/sing-box/env.conf` | 全局环境配置 |
| `/opt/sing-box/creds.env` | 凭据（UUID / Reality Keypair / SS / AnyTLS 等） |
| `/opt/sing-box/warp.env` | WARP 关键参数（历史兼容） |
| `/opt/sing-box/wgcf/` | wgcf 账号与 profile（历史保留） |
| `/var/lib/sing-box-plus/` | 引导模块工作目录（保持原名以兼容已有安装） |

## 支持系统

Debian 11+ / Ubuntu 20.04+ / CentOS Stream 9+ / Rocky 9+ / AlmaLinux 9+ / Fedora 38+（dnf 分支）

## 端口放行

脚本会自动尝试 `ufw` / `firewalld` / `iptables` 放行本机端口。云厂商安全组需自行放行：

```bash
echo "=== 必须放行到云防火墙的端口 ==="
echo "[TCP]"
jq -r '.inbounds[]|[.listen_port, (if .type|test("hysteria2|tuic") then "" else "tcp" end)]|@tsv' /opt/sing-box/config.json \
| awk -F'\t' '$2=="tcp"{print $1}' | sort -n | uniq | paste -sd',' -
echo "[UDP]"
jq -r '.inbounds[]|[.listen_port, (if .type|test("hysteria2|tuic") then "udp" else (if .type=="shadowsocks" then "both" else "" end) end)]|@tsv' /opt/sing-box/config.json \
| awk -F'\t' '$2=="udp"{print $1} $2=="both"{print $1}' | sort -n | uniq | paste -sd',' -
```

## 排错

```bash
ss -lntup | grep -E 'sing-box|LISTEN'
journalctl -u sing-box.service --no-pager -n 100
warp-cli status
```

WARP 报 `illegal base64 data` 时（旧 wgcf 值）：

```bash
rm -f /opt/sing-box/warp.env /opt/sing-box/wgcf/wgcf-profile.conf
bash sing-box-pro.sh    # 重新选择 1) 安装/部署
```
