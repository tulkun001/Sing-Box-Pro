# Sing-Box-Pro

🚀 Sing-Box-Pro 一键管理脚本（20 节点：直连 10 + WARP 10）

开箱即用 20 个节点（直连 10 + WARP 10），含端口一键切换、BBR 加速、分享链接导出等。

## 支持系统

✅ Debian 11+ / Ubuntu 20.04+ / CentOS Stream 9+ / Rocky 9+ / AlmaLinux 9+ / Fedora 38+（dnf 分支）

## 🔑 访问令牌（仓库为 Private，必读）

本仓库是 **Private（私有）**。GitHub 的 `raw.githubusercontent.com` 与 `releases/download`
对私有仓库的**匿名请求一律返回 404**，因此安装前需要一枚只读令牌：

GitHub → Settings → Developer settings → **Fine-grained tokens** → 只勾本仓库 **Contents: Read**

```bash
install -d -m 700 /opt/sing-box
printf '%s' 'gho_xxxxxxxx' > /opt/sing-box/gh_token && chmod 600 /opt/sing-box/gh_token
```

脚本会自动按 `SBP_GH_TOKEN` 环境变量 → `/opt/sing-box/gh_token` → `/var/lib/sing-box-plus/gh_token`
的顺序找令牌，找到后改走 GitHub API 通道取数，资源地址本身不变。

## 📥 一键安装

```bash
TOKEN='gho_xxxxxxxx'
curl -fsSL -H "Authorization: Bearer ${TOKEN}" -H "Accept: application/vnd.github.raw" \
  -o install.sh "https://api.github.com/repos/tulkun001/Sing-Box-Pro/contents/install.sh?ref=main"
SBP_GH_TOKEN="${TOKEN}" bash install.sh
```

令牌已经写进 `/opt/sing-box/gh_token` 的话，直接：

```bash
SBP_GH_TOKEN="$(cat /opt/sing-box/gh_token)" bash install.sh
```

装完后可进入管理菜单：

```bash
bash sing-box-pro.sh
```

## 🧭 功能菜单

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

## 🚦 使用步骤

1. **首次运行脚本 → `1) 安装/部署（20 节点）`**
   - 自动安装 sing-box / jq / curl 等依赖
   - 自动生成凭据与证书、WARP 出站，写入 `config.json`
   - 自动注册 systemd 并启动
2. **查看分享链接 → `2) 查看分享链接（IPv4）` / `6) 查看分享链接（IPv6）`**
   - 直连 10 与 WARP 10 分组输出
   - 可直接导入到 v2rayN / sing-box / Shadowrocket / Mihomo 等
3. **更换端口 → `4) 一键更换所有端口`**
   - 20 个端口全部生成不冲突的新端口
   - 自动重写 `config.json` + 放行端口 + 重启服务
   - （已修复）一次回车即可返回主菜单
4. **开启 BBR → `5) 一键开启 BBR`**
   - 自动检测并设置 `fq + bbr`，提高拥塞控制与队列质量
5. **重启服务 → `3) 重启服务`**
6. **卸载 → `8) 卸载`**
   - 停止服务、移除 systemd、保留数据目录（如需全清自行删除 `/opt/sing-box`）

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
