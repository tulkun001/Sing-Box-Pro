# 资源镜像清单（docs/MIRROR.md）

重构后的 `sing-box-pro.sh` **不再访问任何第三方下载地址**，所有依赖都从本仓库取。
仓库地址：`https://github.com/tulkun001/Sing-Box-Pro`

脚本里的地址全部由下面 3 个变量派生，换仓库只改这 3 行：

```bash
SBP_REPO_OWNER=tulkun001
SBP_REPO_NAME=Sing-Box-Pro
SBP_BRANCH=main   # 也可用环境变量 SBP_BRANCH 覆盖
```

- Release 资产基址：`https://github.com/<OWNER>/<NAME>/releases/download/<TAG>/<ASSET>`
- Raw 基址：`https://raw.githubusercontent.com/<OWNER>/<NAME>/<BRANCH>/<PATH>`
- API 基址：`https://api.github.com/repos/<OWNER>/<NAME>/...`

## 0. 仓库可见性与令牌

本仓库为 **Public**，raw 与 Release 资产均可匿名访问，**安装与下载不需要任何令牌**。
（Public 状态实测：16 个资产匿名 HEAD 的 `Content-Length` 与 API 报告的 size 完全一致，全量下载 200。）

脚本保留了一层令牌兜底，仅在仓库被改回 Private 时生效（令牌只需 `Contents: Read`）：

```bash
install -d -m 700 /opt/sing-box
printf '%s' 'gho_xxxxxxxx' > /opt/sing-box/gh_token && chmod 600 /opt/sing-box/gh_token
```

读取优先级：`SBP_GH_TOKEN` 环境变量 → `/opt/sing-box/gh_token` → `/var/lib/sing-box-plus/gh_token`。
有令牌时，脚本对 raw 走 `contents` API（`Accept: application/vnd.github.raw`），
对 Release 资产走 `releases/tags/<tag>` → `releases/assets/<id>`（`Accept: application/octet-stream`）。
公开仓库下这条通道不会被触发；私有状态下 `sbp_head_ok` 会改查资产清单 / 用 `-r 0-0` range 请求判活（私有 raw 的 HEAD 恒失败）。

---

## 1. Release tag `v1.13.7`（sing-box 本体，来自上游 v1.13.7）

| 资产名 | 大小 | 用途 |
|---|---|---|
| `sing-box-1.13.7-linux-amd64.tar.gz` | 23,458,437 B | x86_64 |
| `sing-box-1.13.7-linux-arm64.tar.gz` | 21,757,827 B | aarch64 |
| `sing-box-1.13.7-linux-armv7.tar.gz` | 18,036,617 B | armv7（armv6 回退到它） |
| `sing-box-1.13.7-linux-386.tar.gz` | 18,362,633 B | i386/i686 |

也接受 `*.tar.xz` / `*.zip`，脚本按 `sing-box-*-linux-<arch>.<ext>` 正则匹配资产名。

## 2. Release tag `jq-1.7.1`（jq 静态二进制兜底，来自 jqlang/jq 1.7.1）

| 资产名 | 大小 | 上游来源 |
|---|---|---|
| `jq-linux-amd64` | 2,319,424 B | `jq-linux-amd64` |
| `jq-linux-arm64` | 1,709,616 B | `jq-linux-arm64` |
| `jq-linux-armv7` | 1,324,676 B | `jq-linux-armhf`（改名） |
| `jq-linux-386` | 2,111,236 B | `jq-linux-i386`（改名） |

Raw 兜底路径（tag 找不到时用）：`bin/jq-linux-<arch>`

## 3. Release tag `wgcf`（历史兼容，来自 ViRb3/wgcf v2.3.1）

| 资产名 | 大小 |
|---|---|
| `wgcf_linux_amd64` | 14,987,424 B |
| `wgcf_linux_arm64` | 13,959,328 B |
| `wgcf_linux_armv7` | 14,614,688 B |
| `wgcf_linux_386` | 14,405,792 B |

## 4. Release tag `warp`（cloudflare-warp 安装包镜像，2026.8.2115.0）

| 资产名 | 大小 | 用途 |
|---|---|---|
| `cloudflare-warp_amd64.deb` | 74,937,866 B | Debian/Ubuntu x86_64 |
| `cloudflare-warp_arm64.deb` | 76,458,206 B | Debian/Ubuntu arm64 |
| `cloudflare-warp_amd64.rpm` | 77,192,097 B | RHEL/CentOS x86_64（el10 构建） |
| `cloudflare-warp_arm64.rpm` | 79,004,671 B | RHEL/CentOS arm64（el10 构建） |

安装方式为 `dpkg -i` / `rpm -Uvh`，不再添加任何第三方 apt/yum 源。

## 5. 仓库根目录必须存在的文件

| 文件 | 用途 |
|---|---|
| `README.md` | WARP 出网自检的探针目标（HTTP 200/404 都算链路通） |

## 6. 重新灌入资产（换仓库或升级版本时）

```bash
# 在能直连 GitHub 的机器上
export SBP_GH_TOKEN=gho_xxx          # 或写到 /opt/sing-box/gh_token
bash tools/mirror-upload.sh          # 下载 + 校验 + 建 tag + 上传 + 回读
SKIP_DL=1 bash tools/mirror-upload.sh   # 资产已下载，只做上传
```

`tools/mirror-upload.sh` 上传时调用 `tools/gh-upload.py`（raw octet-stream body）：
`uploads.github.com` 在某些出口上会把 `curl --data-binary` 判成
`400 Multipart form data required`，而 multipart 又报 `422 Bad Size`，用 Python 直发可绕过。

---

## 缺失时的表现

任何资产缺失，脚本会打印「期望资源」的真实 URL 与应放位置，例如：

```
[错误] 未找到匹配架构(amd64)的 sing-box 资产
[提示] 期望资源：.../releases/download/v1.13.7/sing-box-*-linux-amd64.tar.gz
[提示] 请把该资产上传到本仓库对应位置（见 docs/MIRROR.md）：Releases tag v1.13.7
```

不会静默回退到任何第三方地址。
