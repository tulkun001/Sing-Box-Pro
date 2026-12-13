## 🚀 Sing-Box-Pro 一键搭建多协议节点（20 节点：直连 10 + WARP 10）

📦开箱即用 20 个节点（直连 10 + WARP 10），含端口一键切换、BBR 加速、分享链接导出等。

- ✅ 已适配 Sing-box v1.13.x（固定 v1.13.7）
- ✅ 支持 WARP 出站（官方 warp-cli，更高兼容性，非 wgcf）
- ✅ 一键生成证书（自签），一键 systemd 托管
- ✅ 更换端口后自动重写配置与放行
- ✅ 分享链接分组打印（直连 10 / WARP 10），导入即用
- ✅ WARP 节点，将服务器 IP “变身” 为 Cloudflare 的中性出口，Gemini/Netflix/Disney+/YouTube 等流媒体解锁
- ✅ 新增 AnyTLS 协议（直连 + WARP 各一个），抗流量分析能力更强
- ✅ 分享链接末尾另附 2 条带 `pinnedPeerCertSha256` 的 Hysteria2 节点（直连 + WARP），适配 Xray-core v26.2.6+ 移除 `allowInsecure` 后的证书校验

✨ 默认部署内容（20 个节点）

直连 10：

- VLESS Reality（Vision 流）
- VLESS gRPC Reality
- Trojan Reality
- VMess WS
- Hysteria2（自签证书）
- Hysteria2 + OBFS（salamander）
- Shadowsocks 2022（2022-blake3-aes-256-gcm）
- Shadowsocks（aes-256-gcm）
- TUIC v5（ALPN h3，自签证书）
- AnyTLS（自签证书）

WARP 10：（同上 10 种，出站经 Cloudflare WARP）

WARP 出站更利于流媒体解锁与回程质量。

⚠️注意：Shadowsocks 2022 和 Shadowsocks 协议可能容易被封，不推荐使用。

关于 AnyTLS：这是 sing-box v1.12 起加入的新协议，使用标准 TLS 流量伪装，并通过 Padding 抵抗流量分析。客户端需要 sing-box 1.12+、Mihomo（Clash.Meta）较新版本、Hiddify 较新版本，老版本 v2rayN / Shadowrocket 可能不支持。

## 📢支持系统

- ✅ Debian 11+
- ✅ Ubuntu 20.04+
- ✅ CentOS Stream 9+
- ✅ Rocky 9+
- ✅ AlmaLinux 9+
- ✅ Fedora 38+（dnf 分支）

## 🏠开始之前你需要有一台“海外服务器” (VPS)

VPS (Virtual Private Server)，直译过来就是“虚拟私人服务器”。你可以把它想象成你在国外租了一间小公寓，这间公寓有独立的网络线路，并且24小时不打烊。你的所有网络请求都会先通过这间公寓转发出去。

推荐选择：初学者建议选择国外主流的 VPS 提供商，如：

- Vultr: 按小时计费，配置灵活，全球节点多。
- DigitalOcean: 界面友好，文档丰富，适合新手。
- 搬瓦工 (BandwagonHost): 线路质量好，但价格相对较高。
- Contabo: 价格便宜，配置高，但部分节点速度可能一般。

操作系统 (OS)：强烈推荐选择 Ubuntu 22.04 LTS 或 Debian 11/12。它们稳定、易用，并且有大量的教程支持。


## 📥 一键安装

需以 root 运行（脚本启动即检查 `EUID`，非 root 直接退出）。

```bash
curl -fsSL -o install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh && bash install.sh
```

wget 同样可以：

```bash
wget -O install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh && bash install.sh
```

装完后可进入管理菜单：

```bash
bash sing-box-pro.sh
```

## 🧭 功能菜单

```
=============================================================
 🚀 Sing-Box-Pro 管理脚本 v4.8.0-pro.1 🚀
 脚本更新地址: https://github.com/tulkun001/Sing-Box-Pro

=============================================================
系统加速状态：已启用 BBR
Sing-Box 启动状态：运行中
=============================================================
  1) 安装/部署（20 节点）
  2) 查看分享链接（IPv4）
  6) 查看分享链接（IPv6）
  3) 重启服务
  4) 一键更换所有端口
  5) 一键开启 BBR
  8) 卸载
  0) 退出
=============================================================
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
   - 20 个节点全部重新分配端口
   - 自动重写 `config.json` + 放行端口 + 重启服务
4. **开启 BBR → `5) 一键开启 BBR`**
   - 自动检测并设置 `fq + bbr`，提高拥塞控制与队列质量
5. **重启服务 → `3) 重启服务`**
6. **卸载 → `8) 卸载`**
   - 停止服务、移除 systemd unit、删除 `/opt/sing-box`
   - 二进制与依赖缓存保留，彻底清理见文末「🧹 卸载」

## 📱💻配置你的“乘客” (客户端设置) 

现在服务器已经搭建好了，我们需要在你的设备上安装客户端，并用刚刚获取的配置信息连接到服务器。

### A. Windows 用户：使用 V2RayN

1. **下载 V2RayN**：访问 <https://github.com/2dust/v2rayN/releases> 下载最新版的压缩包（选择 `v2rayN-Core.zip`）。
2. **解压并运行**：将下载的压缩包解压到一个你喜欢的目录，运行 `v2rayN.exe`。
3. **导入配置**：
   - 在任务栏托盘找到 V2RayN 图标（一个小飞机），右键点击。
   - 选择 从剪贴板导入批量URL (如果你复制了URL) 或 扫描屏幕二维码 (如果你在电脑上显示了二维码)。
   - 你也可以手动添加：服务器 -> 添加 VLESS 服务器。然后将服务端输出的 UUID、地址、端口、流控（`xtls-rprx-vision`）、TLS 等信息一一填写。
4. **启用系统代理**：
   - 在 V2RayN 主界面，选择你导入的服务器。
   - 在任务栏托盘图标右键，选择 系统代理 -> 自动配置系统代理。
5. **开始连接**：
   - 确保你的服务器已选中，点击 V2RayN 界面的“启动”按钮或在托盘图标右键选择“启动服务”。
6. **测试连接**：打开浏览器，访问 <https://www.google.com> 或 <https://ip.gs> 查看你的 IP 地址是否已变为 VPS 的 IP。

### B. Android 用户：使用 V2RayNG

1. **下载 V2RayNG**：
   - 在 Google Play 商店搜索 V2RayNG 并安装。
   - 如果没有 Google Play，可以在 <https://github.com/2dust/v2rayNG/releases> 下载最新版 apk 文件安装。
2. **导入配置**：
   - 打开 V2RayNG。
   - 点击右上角的 + 号。
   - 选择 扫描二维码 (扫描你 VPS 终端上显示的二维码) 或 从剪贴板导入 (如果你复制了URL)。
   - 你也可以选择 手动输入 VLESS，然后填入相应信息。
3. **连接**：
   - 在 V2RayNG 主界面，选择你导入的服务器。
   - 点击右下角的圆形连接按钮 (通常是飞机图标)。
   - 首次连接会提示 VPN 权限请求，点击“允许”。
4. **测试连接**：打开浏览器，访问 <https://www.google.com> 或 <https://ip.gs> 确认。

### C. iOS 用户：使用 Shadowrocket 或 Quantumult X (付费)

1. **购买并下载客户端**：在 App Store 搜索 Shadowrocket (俗称小火箭) 或 Quantumult X。这些都是付费应用，需要使用非中国大陆区的 Apple ID 购买。
2. **导入配置**：
   - **Shadowrocket**：打开 Shadowrocket，点击右上角的 + 号，选择 Scan QR Code (扫描二维码) 或 Add URL (复制链接)。
   - **Quantumult X**：打开 Quantumult X，点击右下角的小风车图标进入配置，点击 节点 -> 添加 -> 从剪贴板导入 或 扫描二维码。
3. **启动连接**：
   - **Shadowrocket**：选择导入的节点，打开顶部的连接开关。
   - **Quantumult X**：启用右上角的开关。
4. **测试连接**：浏览器访问 <https://www.google.com> 确认。


## 依赖版本

| 依赖 | 版本 / tag | 来源 |
|---|---|---|
| sing-box | `v1.13.7` | 本仓库 Release tag `v1.13.7` |
| jq（静态兜底） | `jq-1.7.1` | 本仓库 Release tag `jq-1.7.1` |
| wgcf（历史兼容，默认不安装） | `wgcf` | 本仓库 Release tag `wgcf`（代码保留） |
| cloudflare-warp | `warp` | 本仓库 Release tag `warp`（.deb / .rpm） |

## 文件与目录（部署后）

| 路径 | 说明 |
|---|---|
| `/usr/local/bin/sing-box` | sing-box 二进制 |
| `/etc/systemd/system/sing-box.service` | systemd unit（脚本注册） |
| `/opt/sing-box/config.json` | 主配置（自动生成） |
| `/opt/sing-box/data/` | sing-box 数据目录 |
| `/opt/sing-box/cert/{fullchain.pem,key.pem}` | 自签证书 |
| `/opt/sing-box/ports.env` | 20 个端口持久化 |
| `/opt/sing-box/env.conf` | 全局环境配置 |
| `/opt/sing-box/creds.env` | 凭据（UUID / Reality Keypair / SS / AnyTLS 等） |
| `/opt/sing-box/warp.env` | WARP 关键参数（历史兼容） |
| `/opt/sing-box/wgcf/` | wgcf 账号与 profile（历史保留） |
| `/var/lib/sing-box-plus/` | 依赖缓存与工作目录（保持原名以兼容已有安装） |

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

## 🐞 已知问题（v4.8.0-pro.1）

主流程可用。以下为代码审查确认的缺陷，按影响排序；修复前可按「规避」一列自行处理。

| # | 现象 | 原因 | 规避方式 |
|---|---|---|---|
| 1 | 极小概率两个节点分配到同一端口，sing-box 起不来 | `gen_port()` 在命令替换的子 shell 中修改 `PORTS`，去重表不生效（`sing-box-pro.sh:539-545`） | 起不来时执行 `4) 一键更换所有端口` 重掷，或手改 `/opt/sing-box/ports.env` |
| 2 | 部署中途失败仍打印“部署完成”和 20 条链接 | 菜单 1) 用 `set +e` + `\|\| true` 串联，没有失败中止（`sing-box-pro.sh:1454-1464`） | 用 `sing-box check -c /opt/sing-box/config.json` 与 `journalctl -u sing-box -n 50` 复核 |
| 3 | 同机其他用户能读到 UUID / 密码 / Reality 私钥 | `creds.env`、`config.json` 未设权限，默认 644（`sing-box-pro.sh:629`、`1225`） | `chmod 700 /opt/sing-box && chmod 600 /opt/sing-box/*.env /opt/sing-box/config.json` |
| 4 | CentOS 7 等老系统证书生成失败 | `openssl req -addext` 需 1.1.1+，1.0.2 会静默失败（`sing-box-pro.sh:696-698`） | 升级 openssl，或手工生成 `fullchain.pem` / `key.pem` 放入 `/opt/sing-box/cert/` |
| 5 | Alpine / Arch / openSUSE 部署时 WARP 报“未识别的包管理器” | warp-cli 只提供 deb / rpm，而 `ENABLE_WARP` 默认 true（`sing-box-pro.sh:796-798`） | 部署前 `export ENABLE_WARP=false`，只部署 10 个直连节点 |
| 6 | 特殊架构（riscv64 / ppc64le / loongarch64）装上后 `Exec format error` | `arch_map()` 对未知架构回落 `amd64`（`sing-box-pro.sh:454`） | 不要在这些架构上使用，或自行替换为对应架构的二进制 |
| 7 | NAT 型 VPS 生成的链接指向内网 IP | `get_ip4()` 取默认路由源地址，内网出口时拿到 10.x / 192.168.x（`sing-box-pro.sh:505-514`） | `export SBP_PUBLIC_IP=你的公网IP` 后再执行 `2) 查看分享链接` |
| 8 | 换端口后旧端口仍对外放行 | `open_firewall()` 只新增不回收（`sing-box-pro.sh:1252-1272`） | 手动回收：`iptables -D INPUT -p tcp --dport 旧端口 -j ACCEPT`（ufw 用 `ufw delete allow 旧端口/tcp`） |

以上问题不影响默认路径下的正常部署；其中 1、2、3、6 计划在下一版修复。

## 🧹 卸载

在菜单选择 `8) 卸载`。若需彻底清理：

```bash
systemctl stop sing-box.service
systemctl disable sing-box.service
rm -f /etc/systemd/system/sing-box.service
systemctl daemon-reload
rm -rf /opt/sing-box
rm -f /usr/local/bin/sing-box
```

依赖缓存留在 `/var/lib/sing-box-plus`（不删也能用，重装时可省一次下载）；要一并清掉：

```bash
rm -rf /var/lib/sing-box-plus
```
