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

---

## 1) Release tag `v1.13.7`（sing-box 本体）

| 资产名 | 用途 |
|---|---|
| `sing-box-1.13.7-linux-amd64.tar.gz` | x86_64 |
| `sing-box-1.13.7-linux-arm64.tar.gz` | aarch64 |
| `sing-box-1.13.7-linux-armv7.tar.gz` | armv7（armv6 回退到它） |
| `sing-box-1.13.7-linux-386.tar.gz` | i386/i686 |

也接受 `*.tar.xz` / `*.zip`，脚本按 `sing-box-*-linux-<arch>.<ext>` 正则匹配资产名。

## 2) Release tag `jq-1.7.1`（jq 静态二进制兜底）

| 资产名 |
|---|
| `jq-linux-amd64` |
| `jq-linux-arm64` |
| `jq-linux-armv7` |
| `jq-linux-386` |

Raw 兜底路径（tag 找不到时用）：`bin/jq-linux-<arch>`

## 3) Release tag `wgcf`（历史兼容，仅旧 wgcf 分支用）

| 资产名 |
|---|
| `wgcf_linux_amd64` |
| `wgcf_linux_arm64` |
| `wgcf_linux_armv7` |
| `wgcf_linux_386` |

## 4) Release tag `warp`（cloudflare-warp 安装包镜像）

| 资产名 | 用途 |
|---|---|
| `cloudflare-warp_amd64.deb` | Debian/Ubuntu x86_64 |
| `cloudflare-warp_arm64.deb` | Debian/Ubuntu arm64 |
| `cloudflare-warp_amd64.rpm` | RHEL/CentOS x86_64 |
| `cloudflare-warp_arm64.rpm` | RHEL/CentOS arm64 |

安装方式改为 `dpkg -i` / `rpm -Uvh`，不再添加第三方 apt/yum 源。

## 5) 仓库根目录必须存在的文件

| 文件 | 用途 |
|---|---|
| `README.md` | WARP 出网自检的探针目标（HTTP 200/404 都算链路通） |

---

## 缺失时的表现

任何资产缺失，脚本会打印「期望资源」的真实 URL 与应放位置，例如：

```
[错误] 未找到匹配架构(amd64)的 sing-box 资产
[提示] 期望资源：.../releases/download/v1.13.7/sing-box-*-linux-amd64.tar.gz
[提示] 请把该资产上传到本仓库对应位置（见 docs/MIRROR.md）：Releases tag v1.13.7
```

不会静默回退到任何第三方地址。
