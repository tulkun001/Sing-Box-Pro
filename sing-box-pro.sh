#!/usr/bin/env bash
# ============================================================
#  Sing-Box-Pro 管理脚本（20 节点：直连 10 + WARP 10）
#  Version: v4.8.4-pro.1
#  Upstream: Sing-Box-Plus v4.8.0 行为等价重构，全部资源地址指向自有仓库
#  Repo: https://github.com/tulkun001/Sing-Box-Pro
# ============================================================

set -Eeuo pipefail

# ===== [BEGIN] 仓库与资源地址（唯一来源，全文不再出现第三方 URL） =====
# 所有下载地址 / API 端点 / 依赖仓库都从下面这几个变量派生。
# 换仓库只改这里：SBP_REPO_OWNER / SBP_REPO_NAME / SBP_BRANCH
SBP_REPO_OWNER="${SBP_REPO_OWNER:-tulkun001}"
SBP_REPO_NAME="${SBP_REPO_NAME:-Sing-Box-Pro}"
SBP_BRANCH="${SBP_BRANCH:-main}"
SBP_REPO_SLUG="${SBP_REPO_OWNER}/${SBP_REPO_NAME}"
SBP_REPO_URL="https://github.com/${SBP_REPO_SLUG}"
SBP_RAW_BASE="https://raw.githubusercontent.com/${SBP_REPO_SLUG}/${SBP_BRANCH}"
SBP_API_BASE="https://api.github.com/repos/${SBP_REPO_SLUG}"
SBP_REL_BASE="${SBP_REPO_URL}/releases/download"
# 各依赖在本仓库 Release 里的 tag 名（资产命名见 docs/MIRROR.md）
SBP_TAG_SINGBOX="${SBP_TAG_SINGBOX:-${SINGBOX_TAG:-v1.13.7}}"   # 兼容旧名 SINGBOX_TAG
SBP_TAG_JQ="${SBP_TAG_JQ:-jq-1.7.1}"
SBP_TAG_WGCF="${SBP_TAG_WGCF:-wgcf}"
SBP_TAG_WARP="${SBP_TAG_WARP:-warp}"
# WARP 出网自检（可选）：留空则只用 warp-cli status + 端口探测，不访问任何外部 URL
SBP_WARP_TRACE_URL="${SBP_WARP_TRACE_URL:-}"
# 公网 IP 覆盖（可选）：不填则从本机路由推导，不访问任何外部 IP 回显服务
SBP_PUBLIC_IP="${SBP_PUBLIC_IP:-}"
SBP_PUBLIC_IP6="${SBP_PUBLIC_IP6:-}"
# GitHub 访问令牌（可选）：仓库为私有（Private）时必填，公开仓库留空即可。
# 来源优先级：环境变量 SBP_GH_TOKEN → /opt/sing-box/gh_token → ${SBP_ROOT}/gh_token
# 仅 raw.githubusercontent.com / github.com Releases 匿名不可达时才会用到，不会外发到别处。
SBP_GH_TOKEN="${SBP_GH_TOKEN:-}"

# 下载失败时统一提示：让用户知道该往仓库哪个位置放资产
sbp_hint_mirror() { # 用法：sbp_hint_mirror <期望的URL> [资产说明]
  echo "[提示] 期望资源：$1" >&2
  [ -n "${2:-}" ] && echo "[提示] 请把该资产上传到本仓库对应位置（见 docs/MIRROR.md）：$2" >&2
  echo "[提示] 仓库：${SBP_REPO_URL}" >&2
}
# ===== [END] 仓库与资源地址 =====

# 只在交互式终端里设置：`curl ... | bash`、cron、CI 下 stdin 不是终端，stty 会失败，
# 而顶层 `set -e` 会让脚本在入口处直接退出，用户看不到任何提示。
[[ -t 0 ]] && stty erase '^H' 2>/dev/null || true
# ===== [BEGIN] SBP 引导模块 v2.2.0+（包管理器优先 + 二进制回退） =====
# 模式与哨兵
: "${SBP_SOFT:=0}"                               # 1=宽松模式（失败尽量继续），默认 0=严格
: "${SBP_SKIP_DEPS:=0}"                          # 1=启动跳过依赖检查（只在菜单 1) 再装）
: "${SBP_FORCE_DEPS:=0}"                         # 1=强制重新安装依赖
: "${SBP_BIN_ONLY:=0}"                           # 1=强制走二进制模式，不用包管理器
: "${SBP_ROOT:=/var/lib/sing-box-plus}"
: "${SBP_BIN_DIR:=${SBP_ROOT}/bin}"
: "${SBP_DEPS_SENTINEL:=/var/lib/sing-box-plus/.deps_ok}"

mkdir -p "$SBP_BIN_DIR" 2>/dev/null || true
export PATH="$SBP_BIN_DIR:$PATH"

# 工具：下载器 + 轻量重试
dl() { # 用法：dl <URL> <OUT_PATH>
  local url="$1" out="$2"
  if command -v curl >/dev/null 2>&1; then
    # 必须有总时限：只给 --connect-timeout 时，“连上但只吐几个字节”的服务器会让整条安装流程无限挂起。
    # 同时用 --speed-limit/--speed-time 而不是短 --max-time：30MB 的 deb 在慢链路上不该被判失败。
    curl -fsSL --retry 2 --connect-timeout 8 --max-time 900 \
      --speed-limit 1024 --speed-time 60 -o "$out" "$url"
  elif command -v wget >/dev/null 2>&1; then
    timeout 900 wget -qO "$out" --tries=2 --timeout=30 "$url"
  else
    echo "[ERROR] 缺少 curl/wget：无法下载 $url"; return 1
  fi
}
with_retry() { local n=${1:-3}; shift; local i=1; until "$@"; do [ $i -ge "$n" ] && return 1; sleep $((i*2)); i=$((i+1)); done; }

# —— 临时目录统一登记：异常退出 / Ctrl-C / set -e 中途退出时由 trap 清理 —— #
TMP_DIRS=()
MKTMP_OUT=""
trap 'rm -rf "${TMP_DIRS[@]}" 2>/dev/null || true' EXIT INT TERM
mk_tmp(){ # 结果写入 MKTMP_OUT；不能写成 tmp="$(mk_tmp)"：子 shell 里的数组追加会丢失
  MKTMP_OUT="$(mktemp -d)" || return 1
  TMP_DIRS+=("$MKTMP_OUT")
}

# 需要带 Token 的请求统一走这里：Authorization 通过 --config 注入，
# 避免出现在 /proc/<pid>/cmdline（同机任意用户 ps aux 就能看到 token）。
sbp_curl() {
  local t
  t="$(sbp_gh_token)"
  if [ -n "$t" ]; then
    curl --config <(printf 'header = "Authorization: Bearer %s"\n' "$t") "$@"
  else
    curl "$@"
  fi
}

# —— 私有仓库支持：Token 读取 / API 请求 / 带兜底下载 —— #
sbp_gh_token() {
  local t="${SBP_GH_TOKEN:-}" f
  if [ -z "$t" ]; then
    for f in /opt/sing-box/gh_token "${SBP_ROOT}/gh_token"; do
      if [ -r "$f" ]; then t="$(tr -d ' \r\n\t' < "$f" 2>/dev/null || true)"; fi
      [ -n "$t" ] && break
    done
  fi
  printf '%s' "$t"
}
sbp_api_get() { # 用法：sbp_api_get </releases/tags/v1.13.7> → 输出 JSON（有 Token 则自动带上）
  local path="$1"
  sbp_curl -fsSL --retry 2 --connect-timeout 8 \
    -H "Accept: application/vnd.github+json" \
    -H "X-GitHub-Api-Version: 2022-11-28" "${SBP_API_BASE}${path}"
}
sbp_head_ok() { # 用法：sbp_head_ok <URL> → 资产是否可下载（私有仓库走 API 判定，HEAD 对私有 raw/release 不可靠）
  local url="$1" t rest owner repo branch path tag asset id
  curl -fsI --connect-timeout 8 "$url" >/dev/null 2>&1 && return 0
  t="$(sbp_gh_token)"; [ -n "$t" ] || return 1
  case "$url" in
    https://github.com/*/releases/download/*)
      rest="${url#https://github.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"; repo="${rest%%/*}"
      tag="${url#*/releases/download/}"; tag="${tag%%/*}"
      asset="${url##*/}"
      id="$(sbp_api_get "/releases/tags/${tag}" 2>/dev/null | jq -r --arg a "$asset" '.assets[]?|select(.name==$a)|.id' 2>/dev/null | head -n1)"
      { [ -n "$id" ] && [ "$id" != "null" ]; }
      ;;
    https://github.com/*/releases/latest/download/*)
      # latest 直连路径与固定 tag 不同，API 侧要按“最新 release 里找同名资产”判定
      rest="${url#https://github.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"; repo="${rest%%/*}"
      asset="${url##*/}"
      id="$(sbp_api_get "/releases" 2>/dev/null | jq -r --arg a "$asset" '[ .[] | .assets[]? | select(.name==$a) | .id ][0]' 2>/dev/null | head -n1)"
      { [ -n "$id" ] && [ "$id" != "null" ]; }
      ;;
    https://raw.githubusercontent.com/*)
      rest="${url#https://raw.githubusercontent.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}";  rest="${rest#*/}"
      branch="${rest%%/*}"; path="${rest#*/}"
      sbp_curl -fsSL -r 0-0 -o /dev/null --connect-timeout 8 \
        -H "Accept: application/vnd.github.raw" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/contents/${path}?ref=${branch}" 2>/dev/null
      ;;
    *) return 1 ;;
  esac
}
sbp_fetch() { # 用法：sbp_fetch <URL> <OUT>；先匿名直取，失败且本地有 Token 时自动切 GitHub API
  local url="$1" out="$2" t rest owner repo branch path tag asset id
  dl "$url" "$out" 2>/dev/null && return 0
  t="$(sbp_gh_token)"; [ -n "$t" ] || return 1
  command -v curl >/dev/null 2>&1 || return 1
  case "$url" in
    https://raw.githubusercontent.com/*)
      rest="${url#https://raw.githubusercontent.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}";  rest="${rest#*/}"
      branch="${rest%%/*}"; path="${rest#*/}"
      sbp_curl -fsSL --retry 2 --connect-timeout 8 -o "$out" \
        -H "Accept: application/vnd.github.raw" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/contents/${path}?ref=${branch}"
      ;;
    https://github.com/*/releases/download/*)
      rest="${url#https://github.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}";  rest="${rest#*/}"
      rest="${rest#releases/download/}"
      tag="${rest%%/*}"; asset="${rest#*/}"
      id="$(sbp_curl -fsSL --retry 2 --connect-timeout 8 \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/releases/tags/${tag}" 2>/dev/null \
        | jq -r --arg a "$asset" '.assets[]?|select(.name==$a)|.id' 2>/dev/null | head -n1)"
      { [ -n "$id" ] && [ "$id" != "null" ]; } || return 1
      sbp_curl -fsSL --retry 2 --connect-timeout 8 -o "$out" \
        -H "Accept: application/octet-stream" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/releases/assets/${id}"
      ;;
    https://github.com/*/releases/latest/download/*)
      # latest：先在最新 release 里按资产名找 id，再走 assets API（私有仓库必需）
      rest="${url#https://github.com/}"
      owner="${rest%%/*}"; rest="${rest#*/}"
      repo="${rest%%/*}"
      asset="${url##*/}"
      id="$(sbp_curl -fsSL --retry 2 --connect-timeout 8 \
        -H "Accept: application/vnd.github+json" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/releases" 2>/dev/null \
        | jq -r --arg a "$asset" '[ .[] | .assets[]? | select(.name==$a) | .id ][0]' 2>/dev/null | head -n1)"
      { [ -n "$id" ] && [ "$id" != "null" ]; } || return 1
      sbp_curl -fsSL --retry 2 --connect-timeout 8 -o "$out" \
        -H "Accept: application/octet-stream" \
        -H "X-GitHub-Api-Version: 2022-11-28" \
        "https://api.github.com/repos/${owner}/${repo}/releases/assets/${id}"
      ;;
    *) return 1 ;;
  esac
}

# 工具：jq 静态兜底（架构统一走 arch_map，不再保留会静默回落 amd64 的第二套实现）
ensure_jq_static() {
  command -v jq >/dev/null 2>&1 && return 0
  local arch out="$SBP_BIN_DIR/jq" url alt
  arch="$(arch_map)" || { err "当前架构无 jq 二进制可下载（$(uname -m)）"; return 1; }
  url="${SBP_REL_BASE}/${SBP_TAG_JQ}/jq-linux-${arch}"
  alt="${SBP_RAW_BASE}/bin/jq-linux-${arch}"
  if ! sbp_fetch "$url" "$out" || [[ ! -s "$out" ]]; then
    rm -f "$out"
    sbp_fetch "$alt" "$out" || sbp_hint_mirror "$url" "Releases tag ${SBP_TAG_JQ} 下放 jq-linux-amd64 / jq-linux-arm64"
  fi
  # 只判断“文件存在 + 可执行位”会把下载失败留下的 0 字节文件当成功，
  # 之后所有 jq 调用才报 “cannot execute binary file”，报错点离真因很远。
  [[ -s "$out" ]] || { rm -f "$out"; err "jq 下载失败（文件为空）"; return 1; }
  chmod +x "$out" 2>/dev/null || true
  "$out" --version >/dev/null 2>&1 || { err "jq 无法执行（架构不匹配或文件损坏）"; rm -f "$out"; return 1; }
  command -v jq >/dev/null 2>&1
}

# 工具：核心命令自检
sbp_core_ok() {
  local need=(curl jq tar unzip openssl)
  local b; for b in "${need[@]}"; do command -v "$b" >/dev/null 2>&1 || return 1; done
  return 0
}

# —— 包管理器路径 —— #
sbp_detect_pm() {
  if command -v apt-get >/dev/null 2>&1; then PM=apt
  elif command -v dnf      >/dev/null 2>&1; then PM=dnf
  elif command -v yum      >/dev/null 2>&1; then PM=yum
  elif command -v pacman   >/dev/null 2>&1; then PM=pacman
  elif command -v zypper   >/dev/null 2>&1; then PM=zypper
  else PM=unknown; fi
  [ "$PM" = unknown ] && return 1 || return 0
}

# apt 允许发行信息变化（stable→oldstable / Version 变化）
apt_allow_release_change() {
  cat >/etc/apt/apt.conf.d/99allow-releaseinfo-change <<'CONF'
Acquire::AllowReleaseInfoChange::Suite "true";
Acquire::AllowReleaseInfoChange::Version "true";
CONF
}

# 刷新软件仓（含各系兜底）
sbp_pm_refresh() {
  case "$PM" in
    apt)
      apt_allow_release_change
      [[ -f /etc/apt/sources.list ]] && sed -i 's#^deb http://#deb https://#' /etc/apt/sources.list 2>/dev/null || true
      # 修正 bullseye 的 security 行：bullseye/updates → <镜像>/debian-security bullseye-security
      [[ -f /etc/apt/sources.list ]] && sed -i -E 's#^(deb\s+https?://[^ ]*)(/debian-security)?\s+bullseye/updates(.*)$#\1/debian-security bullseye-security\3#' /etc/apt/sources.list || true

      local AOPT=""
      # 无 IPv6 全局地址时强制 IPv4（纯本机判断，不探测外部站点）
      ip -6 addr show scope global 2>/dev/null | grep -q 'inet6' || AOPT='-o Acquire::ForceIPv4=true'

      if ! with_retry 3 apt-get update -y $AOPT; then
        # backports 404 临时注释再试
        sed -i 's#^\([[:space:]]*deb .* bullseye-backports.*\)#\# \1#' /etc/apt/sources.list 2>/dev/null || true
        with_retry 2 apt-get update -y $AOPT -o Acquire::Check-Valid-Until=false || [ "$SBP_SOFT" = 1 ]
      fi
      ;;
    dnf)
      dnf clean metadata || true
      with_retry 3 dnf makecache || [ "$SBP_SOFT" = 1 ]
      ;;
    yum)
      yum clean all || true
      with_retry 3 yum makecache fast || true
      yum install -y epel-release || true   # EL7/老环境便于装 jq 等
      ;;
    pacman)
      pacman-key --init >/dev/null 2>&1 || true
      pacman-key --populate archlinux >/dev/null 2>&1 || true
      with_retry 3 pacman -Syy --noconfirm || [ "$SBP_SOFT" = 1 ]
      ;;
    zypper)
      zypper -n ref || zypper -n ref --force || true
      ;;
  esac
}

# 逐包安装（单个失败不拖累整体）
sbp_pm_install() {
  case "$PM" in
    apt)
      local p; apt-get update -y >/dev/null 2>&1 || true
      for p in "$@"; do apt-get install -y --no-install-recommends "$p" || true; done
      ;;
    dnf)
      local p; for p in "$@"; do dnf install -y "$p" || true; done
      ;;
    yum)
      yum install -y epel-release || true
      local p; for p in "$@"; do yum install -y "$p" || true; done
      ;;
    pacman)
      pacman -Sy --noconfirm || [ "$SBP_SOFT" = 1 ]
      local p; for p in "$@"; do pacman -S --noconfirm --needed "$p" || true; done
      ;;
    zypper)
      zypper -n ref || true
      local p; for p in "$@"; do zypper --non-interactive install "$p" || true; done
      ;;
  esac
}

# 用包管理器装一轮依赖
sbp_install_prereqs_pm() {
  sbp_detect_pm || return 1
  sbp_pm_refresh

  case "$PM" in
    apt)    CORE=(curl jq tar unzip openssl); EXTRA=(ca-certificates xz-utils uuid-runtime iproute2 iptables ufw) ;;
    dnf|yum)CORE=(curl jq tar unzip openssl); EXTRA=(ca-certificates xz util-linux iproute iptables iptables-nft firewalld) ;;
    pacman) CORE=(curl jq tar unzip openssl); EXTRA=(ca-certificates xz util-linux iproute2 iptables) ;;
    zypper) CORE=(curl jq tar unzip openssl); EXTRA=(ca-certificates xz util-linux iproute2 iptables firewalld) ;;
    *) return 1 ;;
  esac

  sbp_pm_install "${CORE[@]}" "${EXTRA[@]}"

  # jq 兜底：安装失败时下载静态 jq
  if ! command -v jq >/dev/null 2>&1; then
    echo "[INFO] 通过包管理器安装 jq 失败，尝试下载静态 jq ..."
    ensure_jq_static || { echo "[ERROR] 无法获取 jq"; return 1; }
  fi

  # 严格模式：核心仍缺则失败
  if ! sbp_core_ok; then
    [ "$SBP_SOFT" = 1 ] || return 1
    echo "[WARN] 核心依赖未就绪（宽松模式继续）"
  fi
  return 0
}

# —— 二进制模式：直接获取 sing-box 可执行文件 —— #
install_singbox_binary() {
  local arch goarch pkg tmp json url fn
  goarch="$(arch_map)" || { echo "[ERROR] 当前架构不受支持：$(uname -m)"; return 1; }
  mk_tmp || return 1; tmp="$MKTMP_OUT"

  ensure_jq_static || { echo "[ERROR] 无法获取 jq，二进制模式失败"; rm -rf "$tmp"; return 1; }
  local api_path="/releases/tags/${SBP_TAG_SINGBOX}"
  [[ "${SBP_TAG_SINGBOX}" == "latest" ]] && api_path="/releases/latest"
  json="$(with_retry 3 sbp_api_get "$api_path")" || json=""
  url="$(printf '%s' "${json:-{\}}" | jq -r --arg a "$goarch" '
    .assets[]? | select(.name|test("linux-" + $a + "\\.(tar\\.(xz|gz)|zip)$")) | .browser_download_url
  ' 2>/dev/null | head -n1)"

  # API 不可用（限流 / 无 Token 访问私有仓库）时，按固定命名拼 Release 资产地址
  if [ -z "$url" ] || [ "$url" = "null" ]; then
    local ver="${SBP_TAG_SINGBOX#v}" dl_prefix="$SBP_REL_BASE/${SBP_TAG_SINGBOX}" resolved=""
    if [[ "${SBP_TAG_SINGBOX}" == "latest" ]]; then
      resolved="$(printf '%s' "${json:-{}}" | jq -r '.tag_name // empty' 2>/dev/null || true)"
      if [[ -n "$resolved" ]]; then
        ver="${resolved#v}"; dl_prefix="${SBP_REL_BASE}/${resolved}"
      else
        ver=""; dl_prefix="${SBP_REPO_URL}/releases/latest/download"
      fi
    fi
    for ext in tar.gz tar.xz zip; do
      url="${dl_prefix}/sing-box-${ver:+${ver}-}linux-${goarch}.${ext}"
      sbp_head_ok "$url" && break || url=""
    done
  fi

  if [ -z "$url" ] || [ "$url" = "null" ]; then
    local hint_prefix="$SBP_REL_BASE/${SBP_TAG_SINGBOX}"
    [[ "${SBP_TAG_SINGBOX}" == "latest" ]] && hint_prefix="${SBP_REPO_URL}/releases/latest/download"
    echo "[ERROR] 未找到匹配架构($goarch)的 sing-box 资产"; sbp_hint_mirror "${hint_prefix}/sing-box-*-linux-${goarch}.tar.gz" "Releases tag ${SBP_TAG_SINGBOX}"; rm -rf "$tmp"; return 1
  fi

  pkg="$tmp/pkg"
  with_retry 3 sbp_fetch "$url" "$pkg" || { rm -rf "$tmp"; return 1; }

  case "$url" in
    *.tar.xz)  if command -v xz >/dev/null 2>&1; then tar -xJf "$pkg" -C "$tmp" || { echo "[ERROR] 解压失败：$url"; rm -rf "$tmp"; return 1; }; else echo "[ERROR] 缺少 xz；请安装 xz/xz-utils 或换 .tar.gz/.zip"; rm -rf "$tmp"; return 1; fi ;;
    *.tar.gz)  tar -xzf "$pkg" -C "$tmp" || { echo "[ERROR] 解压失败：$url"; rm -rf "$tmp"; return 1; } ;;
    *.zip)     unzip -q "$pkg" -d "$tmp" || { echo "[ERROR] 解压失败：$url"; rm -rf "$tmp"; return 1; } ;;
    *)         echo "[ERROR] 未知包格式：$url"; rm -rf "$tmp"; return 1 ;;
  esac

  fn="$(find "$tmp" -type f -name 'sing-box' | head -n1)"
  [ -n "$fn" ] || { echo "[ERROR] 包内未找到 sing-box"; rm -rf "$tmp"; return 1; }

  install -m 0755 "$fn" "$BIN_PATH" || { rm -rf "$tmp"; return 1; }
  "$BIN_PATH" version >/dev/null 2>&1 || { echo "[ERROR] 安装后自检失败：$BIN_PATH 无法运行"; rm -rf "$tmp"; return 1; }
  rm -rf "$tmp"
  echo "[OK] 已安装 sing-box 到 $BIN_PATH"
}

# TLS 证书统一由 mk_cert 生成（$CERT_DIR/key.pem + fullchain.pem），
# 原来的 ensure_tls_cert 是第二套实现（$SBP_ROOT、36500 天），已移除。

# 标记哨兵
sbp_mark_deps_ok() {
  if sbp_core_ok; then
    mkdir -p "$(dirname "$SBP_DEPS_SENTINEL")" && : > "$SBP_DEPS_SENTINEL" || true
  fi
}

# 入口：装依赖 / 二进制回退
sbp_bootstrap() {
  [ "$EUID" -eq 0 ] || { echo "请以 root 运行（或 sudo）"; exit 1; }

  if [ "$SBP_SKIP_DEPS" = 1 ]; then
    echo "[INFO] 已跳过启动时依赖检查（SBP_SKIP_DEPS=1）"
    return 0
  fi

  # 已就绪则跳过
  if [ "$SBP_FORCE_DEPS" != 1 ] && sbp_core_ok && [ -f "$SBP_DEPS_SENTINEL" ] && [ "$SBP_BIN_ONLY" != 1 ]; then
    echo "依赖已安装"
    return 0
  fi

  # 强制二进制模式
  if [ "$SBP_BIN_ONLY" = 1 ]; then
    echo "[INFO] 二进制模式（SBP_BIN_ONLY=1）"
    install_singbox_binary || { echo "[ERROR] 二进制模式安装 sing-box 失败"; exit 1; }
    mk_cert || echo "[WARN] 证书生成失败，可稍后在菜单 1) 重新部署时重试"
    return 0
  fi

  # 包管理器优先
  if sbp_install_prereqs_pm; then
    sbp_mark_deps_ok
    return 0
  fi

  # 回退到二进制模式
  echo "[WARN] 包管理器依赖安装失败，切换到二进制模式"
  install_singbox_binary || { echo "[ERROR] 二进制模式安装 sing-box 失败"; exit 1; }
  mk_cert || echo "[WARN] 证书生成失败，可稍后在菜单 1) 重新部署时重试"
}
# ===== [END] SBP 引导模块 v2.2.0+ =====


# ===== 提前设默认，避免 set -u 早期引用未定义变量导致脚本直接退出 =====
SYSTEMD_SERVICE=${SYSTEMD_SERVICE:-sing-box.service}
BIN_PATH=${BIN_PATH:-/usr/local/bin/sing-box}
SB_DIR=${SB_DIR:-/opt/sing-box}
CONF_JSON=${CONF_JSON:-$SB_DIR/config.json}
DATA_DIR=${DATA_DIR:-$SB_DIR/data}
CERT_DIR=${CERT_DIR:-$SB_DIR/cert}
WGCF_DIR=${WGCF_DIR:-$SB_DIR/wgcf}

# 功能开关（保持稳定默认）
ENABLE_WARP=${ENABLE_WARP:-true}
ENABLE_VLESS_REALITY=${ENABLE_VLESS_REALITY:-true}
ENABLE_VLESS_GRPCR=${ENABLE_VLESS_GRPCR:-true}
ENABLE_TROJAN_REALITY=${ENABLE_TROJAN_REALITY:-true}
ENABLE_HYSTERIA2=${ENABLE_HYSTERIA2:-true}
ENABLE_VMESS_WS=${ENABLE_VMESS_WS:-true}
ENABLE_HY2_OBFS=${ENABLE_HY2_OBFS:-true}
ENABLE_SS2022=${ENABLE_SS2022:-true}
ENABLE_SS=${ENABLE_SS:-true}
ENABLE_TUIC=${ENABLE_TUIC:-true}
ENABLE_ANYTLS=${ENABLE_ANYTLS:-true}
# 1 = WARP 曾被自动降级（不是用户主动关的），下次部署会重试一次并自动恢复
WARP_AUTO_DISABLED=${WARP_AUTO_DISABLED:-0}
# 1 = 对 creds.env 里已存在的 REALITY 偷域名做可用性复检，坏值重抽（换域名会让旧链接失效，默认关）
SBP_REALITY_RECHECK=${SBP_REALITY_RECHECK:-0}

# 常量
SCRIPT_NAME="Sing-Box-Pro 管理脚本"
SCRIPT_VERSION="v4.8.4-pro.1"
REALITY_SERVER=${REALITY_SERVER:-www.microsoft.com}
REALITY_SERVER_PORT=${REALITY_SERVER_PORT:-443}
# REALITY 偷域名池：每个 reality inbound 安装时各自随机抽一个，抽中后写入 creds.env 持久化，
# 重启/重装不会变（不会让旧客户端链接失效）。空格分隔，全部需满足 TLS1.3 + H2、不重定向、未被墙。
REALITY_SERVERS=${REALITY_SERVERS:-"swift.org yahoo.com www.yahoo.com addons.mozilla.org lovelive-anime.jp www.lovelive-anime.jp one-piece.com www.one-piece.com www.microsoft.com www.apple.com gateway.icloud.com"}
GRPC_SERVICE=${GRPC_SERVICE:-grpc}
VMESS_WS_PATH=${VMESS_WS_PATH:-/vm}

# 兼容 sing-box 1.12.x 的旧 wireguard 出站
export ENABLE_DEPRECATED_WIREGUARD_OUTBOUND=${ENABLE_DEPRECATED_WIREGUARD_OUTBOUND:-true}

# ===== 颜色 =====
C_RESET="\033[0m"; C_BOLD="\033[1m"; C_DIM="\033[2m"
C_RED="\033[31m";  C_GREEN="\033[32m"; C_YELLOW="\033[33m"
C_BLUE="\033[34m"; C_CYAN="\033[36m"; C_MAGENTA="\033[35m"
hr(){ printf "${C_DIM}=============================================================${C_RESET}\n"; }

# ===== 基础工具 =====
info(){ echo -e "[${C_CYAN}信息${C_RESET}] $*"; }
ok(){   echo -e "[${C_GREEN}成功${C_RESET}] $*"; }
warn(){ echo -e "[${C_YELLOW}警告${C_RESET}] $*"; }
err(){  echo -e "[${C_RED}错误${C_RESET}] $*" >&2; }
die(){  echo -e "[${C_RED}错误${C_RESET}] $*" >&2; exit 1; }

# --- 架构映射：uname -m -> 发行资产名 ---
arch_map() {
  case "$(uname -m)" in
    x86_64|amd64) echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    armv7l|armv7) echo "armv7" ;;
    armv6l)       err "不支持的 CPU 架构：armv6l（armv7 二进制存在指令集不兼容风险）"; return 1 ;;
    i386|i686)    echo "386"  ;;
    *)            err "不支持的 CPU 架构：$(uname -m)（无对应发行资产，请自行编译或换机）"; return 1 ;;
  esac
}

# --- 依赖安装：兼容 apt / yum / dnf / apk / pacman / zypper ---
ensure_deps() {
  local pkgs=("$@") miss=()
  for p in "${pkgs[@]}"; do command -v "$p" >/dev/null 2>&1 || miss+=("$p"); done
  ((${#miss[@]}==0)) && return 0

  if command -v apt-get >/dev/null 2>&1; then
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y "${miss[@]}" || apt-get install -y --no-install-recommends "${miss[@]}"
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y "${miss[@]}"
  elif command -v yum >/dev/null 2>&1; then
    yum install -y "${miss[@]}"
  elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache "${miss[@]}"
  elif command -v pacman >/dev/null 2>&1; then
    pacman -Sy --noconfirm "${miss[@]}"
  elif command -v zypper >/dev/null 2>&1; then
    zypper --non-interactive install "${miss[@]}"
  else
    err "无法自动安装依赖：${miss[*]}，请手动安装后重试"
    return 1
  fi
}

# BusyBox 的 base64 不认 -w，会落到第二分支；必须去掉换行，否则 vmess:// 链接被截断
b64enc(){ base64 -w 0 2>/dev/null || base64 | tr -d '\n'; }
urlenc(){ # 纯 bash urlencode（不依赖 python）
  # 按字节遍历：默认 UTF-8 locale 下 ${s:i:1} 取的是整个多字节字符，'$c 却只取首字节，
  # 编码结果与 config 里的密码不一致。LC_ALL=C 让下标与长度都按字节算。
  local LC_ALL=C
  local s="$1" out="" c i
  for ((i=0; i<${#s}; i++)); do
    c=${s:i:1}
    case "$c" in
      [a-zA-Z0-9._~-]) out+="$c" ;;
      ' ') out+="%20" ;;
      *) printf -v c "%%%02X" "'$c"; out+="$c" ;;
    esac
  done
  printf "%s" "$out"
}

safe_source_env(){ # 白名单键值解析，不执行配置文件内容
  local f="$1" line key val
  [[ -f "$f" && -r "$f" ]] || return 1
  local allowed=" BIN_PATH ENABLE_WARP ENABLE_VLESS_REALITY ENABLE_VLESS_GRPCR ENABLE_TROJAN_REALITY ENABLE_HYSTERIA2 ENABLE_VMESS_WS ENABLE_HY2_OBFS ENABLE_SS2022 ENABLE_SS ENABLE_TUIC ENABLE_ANYTLS WARP_AUTO_DISABLED SBP_REALITY_RECHECK REALITY_SERVER REALITY_SERVER_PORT GRPC_SERVICE VMESS_WS_PATH SBP_PUBLIC_IP SBP_PUBLIC_IP6 UUID HY2_PWD REALITY_PRIV REALITY_PUB REALITY_SID HY2_PWD2 HY2_OBFS_PWD SS2022_KEY SS_PWD TUIC_UUID TUIC_PWD ANYTLS_PWD RS_VR RS_GR RS_TR RS_VRW RS_GRW RS_TRW PORT_VLESSR PORT_VLESS_GRPCR PORT_TROJANR PORT_HY2 PORT_VMESS_WS PORT_HY2_OBFS PORT_SS2022 PORT_SS PORT_TUIC PORT_ANYTLS PORT_VLESSR_W PORT_VLESS_GRPCR_W PORT_TROJANR_W PORT_HY2_W PORT_VMESS_WS_W PORT_HY2_OBFS_W PORT_SS2022_W PORT_SS_W PORT_TUIC_W PORT_ANYTLS_W WARP_PRIVATE_KEY WARP_PEER_PUBLIC_KEY WARP_ENDPOINT_HOST WARP_ENDPOINT_PORT WARP_ADDRESS_V4 WARP_ADDRESS_V6 WARP_RESERVED_1 WARP_RESERVED_2 WARP_RESERVED_3 "
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "${line//[[:space:]]/}" || "$line" =~ ^[[:space:]]*# ]] && continue
    [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)=(.*)$ ]] || { err "配置文件格式错误：$f"; return 1; }
    key="${BASH_REMATCH[1]}"; val="${BASH_REMATCH[2]}"
    case " $allowed " in *" $key "*) ;; *) err "配置文件包含不允许的变量：$key"; return 1 ;; esac
    printf -v "$key" '%s' "$val"
  done < "$f"
  return 0
}

get_ip4(){ # 取本机出口 IPv4：本机路由推导，不访问任何外部回显服务
  local ip="${SBP_PUBLIC_IP:-}"
  if [[ -z "$ip" ]] && command -v ip >/dev/null 2>&1; then
    ip=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)
  fi
  if [[ -z "$ip" ]] && command -v hostname >/dev/null 2>&1; then
    ip=$(hostname -I 2>/dev/null | tr ' ' '\n' | grep -E '^[0-9]+(\.[0-9]+){3}$' | grep -vE '^127\.' | head -n1 || true)
  fi
  case "$ip" in
    ""|10.*|192.168.*|169.254.*|172.1[6-9].*|172.2[0-9].*|172.3[01].*|127.*)
      err "未检测到可路由的公网 IPv4（NAT/容器型 VPS 请设置 SBP_PUBLIC_IP）"
      return 1 ;;
  esac
  printf '%s' "$ip"
}

get_ip6(){ # 取本机出口 IPv6（无 IPv6 则返回空）
  local ip="${SBP_PUBLIC_IP6:-}"
  if [[ -z "$ip" ]] && command -v ip >/dev/null 2>&1; then
    ip=$(ip -6 route get 2606:4700:4700::1111 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' || true)
  fi
  echo "${ip:-}"
}

# 兼容旧调用：默认返回 IPv4
get_ip(){ get_ip4; }

# URI/分享链接里：IPv6 需要用 [addr] 包起来
fmt_host_for_uri(){
  local ip="$1"
  [[ "$ip" == *:* ]] && printf '[%s]' "$ip" || printf '%s' "$ip"
}

# 必须校验分段结构：只判长度会把 36 个连字符 / 36 个 0 当成合法 UUID，
# 这种值能通过 sing-box check，客户端却全部握手失败，排查成本极高
is_uuid(){ [[ "$1" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; }

ensure_dirs(){
  mkdir -p "$SB_DIR" "$DATA_DIR" "$CERT_DIR" "$WGCF_DIR"
  # creds.env 内含 UUID / 各类密码 / REALITY 私钥：目录与证书不允许其他用户进入或读取
  chmod 700 "$SB_DIR" 2>/dev/null || true
  chmod 700 "$CERT_DIR" 2>/dev/null || true
}

# ===== 端口（20 个互不重复，且避开系统已监听端口） =====
PORTS=()
GEN_PORT=""
USED_PORTS=""   # 系统当前已监听的端口（含 WARP socks 与常用服务），由 collect_used_ports 填充

collect_used_ports(){ # 采集已监听端口：避免随机到 SSH / WARP(40000) / 其它业务端口导致 bind 失败
  local raw=""
  if command -v ss >/dev/null 2>&1; then
    raw="$(ss -lntu 2>/dev/null | awk 'NR>1{print $4}')"
  elif command -v netstat >/dev/null 2>&1; then
    raw="$(netstat -lntu 2>/dev/null | awk 'NR>2{print $4}')"
  fi
  USED_PORTS="$(printf '%s\n' "$raw" | sed 's/.*://' | grep -E '^[0-9]+$' | sort -u | tr '\n' ' ')"
  USED_PORTS+=" 22 80 443 ${WARP_SOCKS_PORT:-40000} "
}

# 结果写入 GEN_PORT 并直接改父 shell 的 PORTS。
# 不能用命令替换（$(...) 会在子 shell 里执行）：PORTS 的追加会丢失，去重表形同虚设。
gen_port() {
  local p
  while :; do
    p=$(( ( RANDOM % 55536 ) + 10000 ))
    [[ " ${PORTS[*]-} " != *" $p "* ]] || continue
    [[ " ${USED_PORTS:-} " != *" $p "* ]] || continue
    break
  done
  PORTS+=("$p")
  GEN_PORT="$p"
}
rand_ports_reset(){ PORTS=(); GEN_PORT=""; }

PORT_VLESSR=""; PORT_VLESS_GRPCR=""; PORT_TROJANR=""; PORT_HY2=""; PORT_VMESS_WS=""
PORT_HY2_OBFS=""; PORT_SS2022=""; PORT_SS=""; PORT_TUIC=""; PORT_ANYTLS=""
PORT_VLESSR_W=""; PORT_VLESS_GRPCR_W=""; PORT_TROJANR_W=""; PORT_HY2_W=""; PORT_VMESS_WS_W=""
PORT_HY2_OBFS_W=""; PORT_SS2022_W=""; PORT_SS_W=""; PORT_TUIC_W=""; PORT_ANYTLS_W=""

save_ports(){ ( umask 077; cat > "$SB_DIR/ports.env" <<EOF
PORT_VLESSR=$PORT_VLESSR
PORT_VLESS_GRPCR=$PORT_VLESS_GRPCR
PORT_TROJANR=$PORT_TROJANR
PORT_HY2=$PORT_HY2
PORT_VMESS_WS=$PORT_VMESS_WS
PORT_HY2_OBFS=$PORT_HY2_OBFS
PORT_SS2022=$PORT_SS2022
PORT_SS=$PORT_SS
PORT_TUIC=$PORT_TUIC
PORT_ANYTLS=$PORT_ANYTLS
PORT_VLESSR_W=$PORT_VLESSR_W
PORT_VLESS_GRPCR_W=$PORT_VLESS_GRPCR_W
PORT_TROJANR_W=$PORT_TROJANR_W
PORT_HY2_W=$PORT_HY2_W
PORT_VMESS_WS_W=$PORT_VMESS_WS_W
PORT_HY2_OBFS_W=$PORT_HY2_OBFS_W
PORT_SS2022_W=$PORT_SS2022_W
PORT_SS_W=$PORT_SS_W
PORT_TUIC_W=$PORT_TUIC_W
PORT_ANYTLS_W=$PORT_ANYTLS_W
EOF
) ; }
load_ports(){ safe_source_env "$SB_DIR/ports.env" || return 1; }

save_all_ports(){
  rand_ports_reset
  collect_used_ports
  local seen="" v val
  for v in PORT_VLESSR PORT_VLESS_GRPCR PORT_TROJANR PORT_HY2 PORT_VMESS_WS PORT_HY2_OBFS PORT_SS2022 PORT_SS PORT_TUIC PORT_ANYTLS \
           PORT_VLESSR_W PORT_VLESS_GRPCR_W PORT_TROJANR_W PORT_HY2_W PORT_VMESS_WS_W PORT_HY2_OBFS_W PORT_SS2022_W PORT_SS_W PORT_TUIC_W PORT_ANYTLS_W; do
    val="${!v:-}"
    # 旧 ports.env 里可能本身就带重复值（旧版子 shell 丢变量时的产物）：发现重复就清空重掷
    if [[ -n "$val" && " $seen " == *" $val "* ]]; then
      printf -v "$v" '%s' ""
      val=""
    fi
    if [[ -n "$val" ]]; then
      PORTS+=("$val"); seen+=" $val"; continue
    fi
    gen_port
    printf -v "$v" '%s' "$GEN_PORT"
    seen+=" $GEN_PORT"
  done
  save_ports
}

# ===== env / creds / warp =====
harden_perm(){ # 收紧敏感文件权限（同机其他用户不可读）
  local f
  chmod 700 "$SB_DIR" 2>/dev/null || true
  chmod 700 "$CERT_DIR" 2>/dev/null || true
  for f in "$SB_DIR"/*.env "$SB_DIR"/*.conf "$CONF_JSON" "$CERT_DIR"/*.pem; do
    [[ -e "$f" ]] || continue
    chmod 600 "$f" 2>/dev/null || true
  done
}

save_env(){ ( umask 077; cat > "$SB_DIR/env.conf" <<EOF
BIN_PATH=$BIN_PATH
ENABLE_VLESS_REALITY=$ENABLE_VLESS_REALITY
ENABLE_VLESS_GRPCR=$ENABLE_VLESS_GRPCR
ENABLE_TROJAN_REALITY=$ENABLE_TROJAN_REALITY
ENABLE_HYSTERIA2=$ENABLE_HYSTERIA2
ENABLE_VMESS_WS=$ENABLE_VMESS_WS
ENABLE_HY2_OBFS=$ENABLE_HY2_OBFS
ENABLE_SS2022=$ENABLE_SS2022
ENABLE_SS=$ENABLE_SS
ENABLE_TUIC=$ENABLE_TUIC
ENABLE_ANYTLS=$ENABLE_ANYTLS
ENABLE_WARP=$ENABLE_WARP
WARP_AUTO_DISABLED=$WARP_AUTO_DISABLED
REALITY_SERVER=$REALITY_SERVER
REALITY_SERVER_PORT=$REALITY_SERVER_PORT
GRPC_SERVICE=$GRPC_SERVICE
VMESS_WS_PATH=$VMESS_WS_PATH
EOF
) ; }
load_env(){ safe_source_env "$SB_DIR/env.conf" || true; }

save_creds(){ ( umask 077; cat > "$SB_DIR/creds.env" <<EOF
UUID=$UUID
HY2_PWD=$HY2_PWD
REALITY_PRIV=$REALITY_PRIV
REALITY_PUB=$REALITY_PUB
REALITY_SID=$REALITY_SID
HY2_PWD2=$HY2_PWD2
HY2_OBFS_PWD=$HY2_OBFS_PWD
SS2022_KEY=$SS2022_KEY
SS_PWD=$SS_PWD
TUIC_UUID=$TUIC_UUID
TUIC_PWD=$TUIC_PWD
ANYTLS_PWD=$ANYTLS_PWD
RS_VR=$RS_VR
RS_GR=$RS_GR
RS_TR=$RS_TR
RS_VRW=$RS_VRW
RS_GRW=$RS_GRW
RS_TRW=$RS_TRW
EOF
) ; harden_perm; }
load_creds(){ safe_source_env "$SB_DIR/creds.env" || return 1; }

save_warp(){ ( umask 077; cat > "$SB_DIR/warp.env" <<EOF
WARP_PRIVATE_KEY=$WARP_PRIVATE_KEY
WARP_PEER_PUBLIC_KEY=$WARP_PEER_PUBLIC_KEY
WARP_ENDPOINT_HOST=$WARP_ENDPOINT_HOST
WARP_ENDPOINT_PORT=$WARP_ENDPOINT_PORT
WARP_ADDRESS_V4=$WARP_ADDRESS_V4
WARP_ADDRESS_V6=$WARP_ADDRESS_V6
WARP_RESERVED_1=$WARP_RESERVED_1
WARP_RESERVED_2=$WARP_RESERVED_2
WARP_RESERVED_3=$WARP_RESERVED_3
EOF
) ; }
load_warp(){ safe_source_env "$SB_DIR/warp.env" || return 1; }

# 生成 8 字节十六进制（16 个 hex 字符）
rand_hex8(){
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 8 | tr -d "\n"
  else
    # 兜底：没有 openssl 时用 hexdump
    hexdump -v -n 8 -e '1/1 "%02x"' /dev/urandom
  fi
}
rand_b64_32(){ openssl rand -base64 32 | tr -d "\n"; }

# 从 REALITY_SERVERS 池里随机抽一个域名（池为空则回退到 REALITY_SERVER）
pick_reality(){
  local arr=($REALITY_SERVERS); local n=${#arr[@]}
  (( n == 0 )) && { printf '%s' "$REALITY_SERVER"; return; }
  printf '%s' "${arr[$((RANDOM % n))]}"
}

# REALITY 偷域名必须满足 TLS1.3 + ALPN h2，否则客户端握手直接失败（链接能导入却连不上）。
# 探测失败/超时按“不可用”处理；openssl 不可用时按“可用”处理，避免装不上。
reality_domain_ok(){ # 用法：reality_domain_ok <域名> → 0 可用
  local d="$1"
  command -v openssl >/dev/null 2>&1 || return 0
  timeout 6 openssl s_client -connect "${d}:${REALITY_SERVER_PORT:-443}" -servername "$d" \
      -tls1_3 -alpn h2 </dev/null 2>/dev/null | grep -q "ALPN protocol: h2"
}

# 最多试 6 个候选，全失败返回空串
pick_reality_probed(){
  local cand i
  for i in 1 2 3 4 5 6; do
    cand="$(pick_reality)"
    [[ -n "$cand" ]] || break
    reality_domain_ok "$cand" && { printf '%s' "$cand"; return 0; }
  done
  printf ''
}
# 探测通过就用候选，否则回退到 REALITY_SERVER（默认 www.microsoft.com，TLS1.3+h2 稳定）
pick_reality_safe(){
  local d; d="$(pick_reality_probed)"
  [[ -n "$d" ]] || d="$REALITY_SERVER"
  printf '%s' "$d"
}

gen_uuid(){
  local u=""
  if [[ -x "$BIN_PATH" ]]; then u=$("$BIN_PATH" generate uuid 2>/dev/null | head -n1); fi
  if [[ -z "$u" ]] && command -v uuidgen >/dev/null 2>&1; then u=$(uuidgen | head -n1); fi
  if [[ -z "$u" ]]; then u=$(cat /proc/sys/kernel/random/uuid | head -n1); fi
  printf '%s' "$u" | tr -d '\r\n'
}
gen_reality(){ "$BIN_PATH" generate reality-keypair; }

mk_cert(){
  local crt="$CERT_DIR/fullchain.pem" key="$CERT_DIR/key.pem" cnf rc=0
  if [[ ! -s "$crt" || ! -s "$key" ]]; then
    ensure_dirs
    # 走 mk_tmp 而不是裸 mktemp：临时配置进 TMP_DIRS，Ctrl-C / SIGTERM 时由 trap 一并清掉，
    # 不会在 /tmp 里堆 tmp.XXXXXX（openssl 之前被中断时原写法必残留）。
    mk_tmp || return 1
    cnf="$MKTMP_OUT/openssl.cnf"
    cat > "$cnf" <<EOF
[req]
distinguished_name = dn
prompt             = no
x509_extensions    = v3_req
[dn]
CN = $REALITY_SERVER
[v3_req]
subjectAltName = DNS:$REALITY_SERVER
basicConstraints = CA:FALSE
keyUsage = digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
EOF
    # 用 -config 传 SAN，而不用 openssl req 的 addext 选项：1.1.1 之前（如 CentOS 7 的 1.0.2）
    # 没有该选项，旧版会静默失败且不提示。
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
      -days 3650 -nodes -keyout "$key" -out "$crt" -config "$cnf" >/dev/null 2>&1 || rc=$?
    rm -f "$cnf"
    if (( rc != 0 )) || [[ ! -s "$crt" || ! -s "$key" ]]; then
      err "证书生成失败（openssl $(openssl version 2>/dev/null | awk '{print $2}')）"
      err "请升级 openssl（>= 1.1.1），或手工生成自签证书放到 $crt 与 $key"
      return 1
    fi
    chmod 600 "$crt" "$key" 2>/dev/null || true
  fi
  CRT_SHA256=$(openssl x509 -in "$crt" -fingerprint -sha256 -noout \
    | sed 's/.*Fingerprint=//;s/://g' | tr 'A-F' 'a-f')
  if [[ -z "${CRT_SHA256:-}" ]]; then
    err "读取证书 SHA256 指纹失败：$crt"
    return 1
  fi
}

ensure_creds(){
  [[ -z "${UUID:-}" ]] && UUID=$(gen_uuid)
  is_uuid "$UUID" || UUID=$(gen_uuid)
  [[ -z "${HY2_PWD:-}" ]] && HY2_PWD=$(rand_b64_32)
  if [[ -z "${REALITY_PRIV:-}" || -z "${REALITY_PUB:-}" || -z "${REALITY_SID:-}" ]]; then
    readarray -t RKP < <(gen_reality || true)
    REALITY_PRIV=$(printf "%s\n" "${RKP[@]}" | awk '/PrivateKey/{print $2}')
    REALITY_PUB=$(printf "%s\n" "${RKP[@]}" | awk '/PublicKey/{print $2}')
    # 空密钥会被原样写进 creds.env：jq 照样能生成 JSON，直到 sing-box check 才报“配置无效”，
    # 用户会去查配置而不是二进制，所以在这里就把失败归因说清楚。
    [[ -n "$REALITY_PRIV" && -n "$REALITY_PUB" ]] \
      || { err "REALITY 密钥生成失败：$BIN_PATH generate reality-keypair 无输出"; return 1; }
    REALITY_SID=$(rand_hex8)
  fi
  [[ -z "${HY2_PWD2:-}" ]] && HY2_PWD2=$(rand_b64_32)
  [[ -z "${HY2_OBFS_PWD:-}" ]] && HY2_OBFS_PWD=$(openssl rand -base64 16 | tr -d "\n")
  [[ -z "${SS2022_KEY:-}" ]] && SS2022_KEY=$(rand_b64_32)
  [[ -z "${SS_PWD:-}" ]] && SS_PWD=$(openssl rand -base64 24 | tr -d "=\n" | tr "+/" "-_")
  TUIC_UUID="$UUID"; TUIC_PWD="$UUID"
  [[ -z "${ANYTLS_PWD:-}" ]] && ANYTLS_PWD=$(rand_b64_32)
  # 每个 reality inbound 独立随机偷一个域名（首次安装抽取后持久化）
  [[ -z "${RS_VR:-}"  ]] && RS_VR=$(pick_reality_safe)    # vless-reality
  [[ -z "${RS_GR:-}"  ]] && RS_GR=$(pick_reality_safe)    # vless-grpc-reality
  [[ -z "${RS_TR:-}"  ]] && RS_TR=$(pick_reality_safe)    # trojan-reality
  [[ -z "${RS_VRW:-}" ]] && RS_VRW=$(pick_reality_safe)   # vless-reality-warp
  [[ -z "${RS_GRW:-}" ]] && RS_GRW=$(pick_reality_safe)   # vless-grpc-reality-warp
  [[ -z "${RS_TRW:-}" ]] && RS_TRW=$(pick_reality_safe)   # trojan-reality-warp

  # 已抽到的域名默认保留（换域名会让所有旧链接失效）；但域名被墙/关掉 TLS1.3 后
  # 原值会永久固化，表现为“能导入、连不上”且无提示。SBP_REALITY_RECHECK=1 时复检并重抽坏值。
  if [[ "${SBP_REALITY_RECHECK:-0}" = "1" ]]; then
    local _v _d
    for _v in RS_VR RS_GR RS_TR RS_VRW RS_GRW RS_TRW; do
      _d="${!_v:-}"
      if [[ -n "$_d" ]] && ! reality_domain_ok "$_d"; then
        printf -v "$_v" '%s' "$(pick_reality_safe)"
        warn "REALITY 偷域名不可用，已重抽：$_d -> ${!_v}"
      fi
    done
  fi
  save_creds
}

# 部署前预检：cloudflare-warp 只提供 deb / rpm，其他发行版直接降级为"仅直连节点"，
# 避免把 warp outbound 写进 config 却在系统上根本装不上客户端。
precheck_warp_support(){
  [[ "${ENABLE_WARP:-true}" == "true" ]] || return 0
  if command -v apt-get >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1 || command -v yum >/dev/null 2>&1; then
    return 0
  fi
  err "当前系统没有 apt / yum / dnf，cloudflare-warp 无可用安装包"
  err "自动关闭 WARP：本次只部署 10 个直连节点（需要 WARP 请改用 Debian / Ubuntu / RHEL 系）"
  # 区分“用户显式关闭”与“自动降级”：只置 WARP_AUTO_DISABLED 标记，不把 ENABLE_WARP 永久写死，
  # 否则用户装好 warp-cli 后脚本也永远不会再尝试（见 write_config 的自动恢复逻辑）。
  WARP_AUTO_DISABLED=1
  ENABLE_WARP=false
  save_env
  return 1
}

# ===== WARP（官方 warp-cli，proxy 模式）一键安装/修复 =====
# 说明：
# - 本脚本强制使用官方 cloudflare-warp (warp-cli) 提供本地 SOCKS5 (默认 127.0.0.1:40000)
# - sing-box 的 tag=warp 出站固定走该 SOCKS5
WARP_SOCKS_HOST="${WARP_SOCKS_HOST:-127.0.0.1}"
WARP_SOCKS_PORT="${WARP_SOCKS_PORT:-40000}"

install_warpcli(){
  command -v warp-cli >/dev/null 2>&1 && return 0
  local goarch tmp pkg
  # 不判 arch_map 的返回值时，goarch 为空会拼出 cloudflare-warp_.deb，
  # 下载 404 后提示“请上传 cloudflare-warp_amd64.deb”，把架构不支持伪装成仓库缺文件。
  goarch="$(arch_map)" || { err "当前架构无 cloudflare-warp 安装包：$(uname -m)"; return 1; }
  mk_tmp || return 1; tmp="$MKTMP_OUT"

  if command -v apt-get >/dev/null 2>&1; then
    info "安装 cloudflare-warp（本仓库镜像 / Debian·Ubuntu）..."
    apt-get update -y >/dev/null 2>&1 || true
    apt-get install -y curl gpg lsb-release ca-certificates >/dev/null 2>&1 || true
    pkg="${tmp}/warp.deb"
    if ! sbp_fetch "${SBP_REL_BASE}/${SBP_TAG_WARP}/cloudflare-warp_${goarch}.deb" "$pkg"; then
      sbp_hint_mirror "${SBP_REL_BASE}/${SBP_TAG_WARP}/cloudflare-warp_${goarch}.deb" "Releases tag ${SBP_TAG_WARP} 下放 cloudflare-warp_amd64.deb / _arm64.deb"
      rm -rf "$tmp"; return 1
    fi
    dpkg -i "$pkg" >/dev/null 2>&1 || apt-get install -f -y >/dev/null 2>&1 || true
  elif command -v yum >/dev/null 2>&1 || command -v dnf >/dev/null 2>&1; then
    info "安装 cloudflare-warp（本仓库镜像 / CentOS·RHEL）..."
    pkg="${tmp}/warp.rpm"
    if ! sbp_fetch "${SBP_REL_BASE}/${SBP_TAG_WARP}/cloudflare-warp_${goarch}.rpm" "$pkg"; then
      sbp_hint_mirror "${SBP_REL_BASE}/${SBP_TAG_WARP}/cloudflare-warp_${goarch}.rpm" "Releases tag ${SBP_TAG_WARP} 下放 cloudflare-warp_amd64.rpm / _arm64.rpm"
      rm -rf "$tmp"; return 1
    fi
    if command -v dnf >/dev/null 2>&1; then dnf install -y "$pkg" >/dev/null 2>&1 || rpm -Uvh --replacepkgs "$pkg" >/dev/null 2>&1 || true
    else yum install -y "$pkg" >/dev/null 2>&1 || rpm -Uvh --replacepkgs "$pkg" >/dev/null 2>&1 || true; fi
  else
    err "未识别的包管理器，无法自动安装 cloudflare-warp"
    rm -rf "$tmp"; return 1
  fi

  rm -rf "$tmp"
  command -v warp-cli >/dev/null 2>&1
}

ensure_warpcli_proxy(){
  [[ "${ENABLE_WARP:-true}" == "true" ]] || return 0

  install_warpcli || return 1

  systemctl enable --now warp-svc >/dev/null 2>&1 || true

  # 已注册则跳过；未注册则自动同意条款
  if ! warp-cli registration show >/dev/null 2>&1; then
    info "正在初始化 Cloudflare WARP"

    # warp-cli 强制检测 TTY，非 TTY 拒绝输入，需模拟真实终端注入 y
    # 优先级：python3 pty（最可靠）→ expect → 安装 python3 兜底

    if command -v python3 >/dev/null 2>&1; then
      python3 - <<'PYEOF' 2>/dev/null || true
import pty, os, time, select, sys

def run():
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("warp-cli", ["warp-cli", "registration", "new"])
    else:
        answered = False
        for _ in range(30):
            r, _, _ = select.select([fd], [], [], 1)
            if r:
                try:
                    data = os.read(fd, 4096).decode(errors="ignore")
                except OSError:
                    break
                if not answered and ("y/N" in data or "y/n" in data):
                    time.sleep(0.2)
                    os.write(fd, b"y\n")
                    answered = True
                if "Success" in data:
                    sys.exit(0)
            try:
                ret = os.waitpid(pid, os.WNOHANG)
                if ret[0] != 0:
                    break
            except ChildProcessError:
                break
        try:
            os.waitpid(pid, 0)
        except Exception:
            pass
        sys.exit(1)

run()
PYEOF

    elif command -v expect >/dev/null 2>&1; then
      expect -c '
        spawn warp-cli registration new
        expect -re {[yY]/[nN]}
        send "y\r"
        expect eof
      ' >/dev/null 2>&1 || true

    else
      # 尝试安装 python3（兜底）
      warn "未找到 python3/expect，尝试安装 python3..."
      if command -v apt-get >/dev/null 2>&1; then
        apt-get install -y python3 >/dev/null 2>&1 || true
      elif command -v dnf >/dev/null 2>&1; then
        dnf install -y python3 >/dev/null 2>&1 || true
      elif command -v yum >/dev/null 2>&1; then
        yum install -y python3 >/dev/null 2>&1 || true
      elif command -v pacman >/dev/null 2>&1; then
        pacman -Sy --noconfirm python >/dev/null 2>&1 || true
      elif command -v zypper >/dev/null 2>&1; then
        zypper --non-interactive install python3 >/dev/null 2>&1 || true
      fi

      if command -v python3 >/dev/null 2>&1; then
        python3 - <<'PYEOF' 2>/dev/null || true
import pty, os, time, select, sys

def run():
    pid, fd = pty.fork()
    if pid == 0:
        os.execvp("warp-cli", ["warp-cli", "registration", "new"])
    else:
        answered = False
        for _ in range(30):
            r, _, _ = select.select([fd], [], [], 1)
            if r:
                try:
                    data = os.read(fd, 4096).decode(errors="ignore")
                except OSError:
                    break
                if not answered and ("y/N" in data or "y/n" in data):
                    time.sleep(0.2)
                    os.write(fd, b"y\n")
                    answered = True
                if "Success" in data:
                    sys.exit(0)
            try:
                ret = os.waitpid(pid, os.WNOHANG)
                if ret[0] != 0:
                    break
            except ChildProcessError:
                break
        try:
            os.waitpid(pid, 0)
        except Exception:
            pass
        sys.exit(1)

run()
PYEOF
      else
        err "无法自动完成 WARP 注册（缺少 python3/expect），请手动运行：warp-cli registration new"
        return 1
      fi
    fi

    sleep 2
    if ! warp-cli registration show >/dev/null 2>&1; then
      err "WARP 注册失败，请手动运行：warp-cli registration new"; return 1
    fi
  fi

  # proxy 模式：不改系统默认路由，设置失败时不再继续
  warp-cli mode proxy >/dev/null 2>&1 || { err "WARP proxy 模式设置失败，停止连接"; return 1; }

  # 连接
  warp-cli connect >/dev/null 2>&1 || { err "WARP 连接失败"; return 1; }

  # 等待 socks 端口监听
  for i in {1..12}; do
    if ss -lntp 2>/dev/null | grep -q ":${WARP_SOCKS_PORT}\b" || netstat -lntp 2>/dev/null | grep -q ":${WARP_SOCKS_PORT}\b"; then
      break
    fi
    sleep 1
  done

  if !( ss -lntp 2>/dev/null | grep -q ":${WARP_SOCKS_PORT}\b" || netstat -lntp 2>/dev/null | grep -q ":${WARP_SOCKS_PORT}\b" ); then
    err "WARP SOCKS5 端口 ${WARP_SOCKS_PORT} 未监听（warp-svc/warp-cli 可能未正常工作）"
    systemctl status warp-svc --no-pager | head -80 || true
    journalctl -u warp-svc -n 120 --no-pager || true
    return 1
  fi

  # 真正可用性测试：经 SOCKS5 拉取本仓库资源（自有地址，不依赖任何第三方 URL）
  # 判定：000 = 链路不通；其余（2xx / 401 / 404，仓库私有或匿名无权限时返回 404）都说明出网链路已通
  local probe_code="000"
  if ! probe_code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 12 \
      --proxy "socks5h://${WARP_SOCKS_HOST}:${WARP_SOCKS_PORT}" \
      "${SBP_RAW_BASE}/README.md" 2>/dev/null); then
    probe_code="000"
  fi
  if [[ "$probe_code" = "000" || -z "$probe_code" ]]; then
    err "WARP 代理测试失败：SOCKS5 ${WARP_SOCKS_HOST}:${WARP_SOCKS_PORT} 无法出网"
    warp-cli disconnect >/dev/null 2>&1 || true
    warp-cli status || true
    return 1
  fi
  if ! warp-cli status 2>/dev/null | grep -qi "connected\|已连接"; then
    err "WARP 代理测试失败：warp-cli 状态非 Connected"
    warp-cli disconnect >/dev/null 2>&1 || true
    warp-cli status || true
    return 1
  fi
  # 可选深检：设置为本仓库/自有地址时才跑，默认不做外部访问
  if [[ -n "${SBP_WARP_TRACE_URL}" ]]; then
    if ! curl -fsSL --max-time 10 --proxy "socks5h://${WARP_SOCKS_HOST}:${WARP_SOCKS_PORT}" "${SBP_WARP_TRACE_URL}" | grep -q "warp=on"; then
      err "WARP 深检失败：${SBP_WARP_TRACE_URL} 未返回 warp=on"
      return 1
    fi
  fi

  ok "WARP proxy 已就绪：socks5://${WARP_SOCKS_HOST}:${WARP_SOCKS_PORT}"
  return 0
}

# ===== 依赖与安装 =====
# （原 install_deps 只支持 apt 且与 ensure_deps 重复，已移除：依赖统一走 ensure_deps/sbp_bootstrap）

# ===== 安装 / 更新 sing-box（GitHub Releases）=====
install_singbox() {

  # 已安装且未要求强制升级则直接返回；SBP_SINGBOX_FORCE=1 可强制重装/升级到当前发布版本
  if [[ -x "$BIN_PATH" && "${SBP_SINGBOX_FORCE:-0}" != "1" ]]; then
    info "检测到 sing-box：$("$BIN_PATH" version 2>/dev/null | head -n1)（SBP_SINGBOX_FORCE=1 可强制重装）"
    return 0
  fi

  # 依赖
  ensure_deps curl jq tar || return 1
  command -v xz >/dev/null 2>&1 || ensure_deps xz-utils >/dev/null 2>&1 || true
  command -v unzip >/dev/null 2>&1 || ensure_deps unzip   >/dev/null 2>&1 || true

  local repo="${SBP_REPO_SLUG}"
  local tag="${SBP_TAG_SINGBOX}"   # 允许用环境变量固定版本，如 v1.13.7
  local arch; arch="$(arch_map)"
  local api url tmp pkg re rel_path

  info "下载 sing-box (${arch}) ..."

  # 取 release JSON（本仓库）
  if [[ "$tag" = "latest" ]]; then
    rel_path="/releases/latest"
  else
    rel_path="/releases/tags/${tag}"
  fi

  # 资产名匹配：兼容 tar.gz / tar.xz / zip
  # 典型名称：sing-box-1.12.7-linux-amd64.tar.gz
  re="^sing-box-.*-linux-${arch}\\.(tar\\.(gz|xz)|zip)$"

  # 先在目标 release 里找；找不到再从所有 releases 里兜底
  url="$(sbp_api_get "$rel_path" | jq -r --arg re "$re" '.assets[]? | select(.name | test($re)) | .browser_download_url' 2>/dev/null | head -n1)"
  if [[ -z "$url" || "$url" = "null" ]]; then
    url="$(sbp_api_get "/releases" \
           | jq -r --arg re "$re" '[ .[] | .assets[] | select(.name | test($re)) | .browser_download_url ][0]' 2>/dev/null)"
  fi
  if [[ -z "$url" || "$url" = "null" ]]; then
    # 私有仓库 / API 限流兜底：按固定命名直连 Release 资产
    # latest 的直连路径是 /releases/latest/download/，不是 /releases/download/latest/
    local ver="${tag#v}" dl_prefix
    if [[ "$tag" = "latest" ]]; then
      ver=""; dl_prefix="${SBP_REPO_URL}/releases/latest/download"
    else
      dl_prefix="${SBP_REL_BASE}/${tag}"
    fi
    for ext in tar.gz tar.xz zip; do
      url="${dl_prefix}/sing-box-${ver:+${ver}-}linux-${arch}.${ext}"
      sbp_head_ok "$url" && break || url=""
    done
  fi
  [[ -n "$url" ]] || { err "下载 sing-box 失败：未匹配到发行包（arch=${arch} tag=${tag})"; sbp_hint_mirror "${SBP_REPO_URL}/releases/tag/${tag}" "Releases tag ${tag}"; return 1; }


  mk_tmp || return 1; tmp="$MKTMP_OUT"; pkg="${tmp}/pkg"
  if ! with_retry 3 sbp_fetch "$url" "$pkg"; then
    rm -rf "$tmp"; err "下载 sing-box 失败"; return 1
  fi

  # 可选完整性校验：发布目录里带 SHA256SUMS 就校验；没有则明确提示跳过，而不是静默默认可信
  if command -v sha256sum >/dev/null 2>&1; then
    local sums="${tmp}/SHA256SUMS" asset sha_want sha_got
    asset="${url##*/}"
    if sbp_fetch "$(dirname "$url")/SHA256SUMS" "$sums" >/dev/null 2>&1; then
      sha_want="$(awk -v f="$asset" '$2==f || $2=="*"f {print $1; exit}' "$sums" 2>/dev/null)"
      if [[ -n "${sha_want:-}" ]]; then
        sha_got="$(sha256sum "$pkg" | awk '{print $1}')"
        if [[ "$sha_got" != "$sha_want" ]]; then
          rm -rf "$tmp"; err "校验失败：发布包 SHA256 不匹配（${asset}）"; return 1
        fi
        ok "SHA256 校验通过：${asset}"
      else
        warn "SHA256SUMS 中无 ${asset} 条目，跳过完整性校验"
      fi
    else
      warn "未获取到 SHA256SUMS，跳过完整性校验（发布目录未提供）"
    fi
  else
    warn "系统缺少 sha256sum，跳过完整性校验"
  fi

  # 解压（解压失败必须报错返回，否则后面 find 不到二进制只会给出误导性提示）
  if echo "$url" | grep -qE '\.tar\.gz$|\.tgz$'; then
    tar -xzf "$pkg" -C "$tmp" || { rm -rf "$tmp"; err "解压失败：$url"; return 1; }
  elif echo "$url" | grep -qE '\.tar\.xz$'; then
    tar -xJf "$pkg" -C "$tmp" || { rm -rf "$tmp"; err "解压失败：$url"; return 1; }
  elif echo "$url" | grep -qE '\.zip$'; then
    unzip -q "$pkg" -d "$tmp" || { rm -rf "$tmp"; err "解压失败：$url"; return 1; }
  else
    rm -rf "$tmp"; err "未知包格式：$url"; return 1
  fi

  # 找到二进制并安装
  local bin
  bin="$(find "$tmp" -type f -name 'sing-box' | head -n1)"
  [[ -n "$bin" ]] || { rm -rf "$tmp"; err "解压失败：未找到 sing-box 可执行文件"; return 1; }

  # 安装失败不能继续打印“安装完成”：只读根分区、无权限、磁盘满是常见失败点
  if ! install -m 0755 "$bin" "$BIN_PATH"; then
    rm -rf "$tmp"; err "安装失败：无法写入 $BIN_PATH（检查权限 / 是否只读文件系统 / 磁盘空间）"; return 1
  fi
  # 装完立刻验活：install 返回 0 也可能装了个架构不符或损坏的二进制
  if ! "$BIN_PATH" version >/dev/null 2>&1; then
    rm -rf "$tmp"; err "安装后自检失败：$BIN_PATH 无法运行（架构不符或文件损坏）"; return 1
  fi
  rm -rf "$tmp"
  info "安装完成：$("$BIN_PATH" version | head -n1)"
}

# ===== systemd =====
write_systemd(){
  local svc_after="network-online.target" svc_desc="Sing-Box (Native)"
  if [[ "${ENABLE_WARP:-true}" == "true" ]]; then
    svc_after="network-online.target warp-svc.service"
    svc_desc="Sing-Box (Native + WARP)"
  fi
  cat > "/etc/systemd/system/${SYSTEMD_SERVICE}" <<EOF
[Unit]
Description=${svc_desc}
After=${svc_after}
Wants=${svc_after}
Requires=network-online.target

[Service]
Type=simple
Environment=ENABLE_DEPRECATED_LEGACY_DNS_SERVERS=true
ExecStart="${BIN_PATH}" run -c "${CONF_JSON}" -D "${DATA_DIR}"
Restart=on-failure
RestartSec=3
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable "${SYSTEMD_SERVICE}" >/dev/null 2>&1 || true
}

# ===== 写 config.json（使用你提供的稳定配置逻辑） =====
write_config(){
  ensure_dirs
  load_env                                        # 内部已 || true
  # 首次部署时 creds.env / ports.env 尚不存在：缺文件就继续，文件存在但读不出来才是故障
  if [[ -f "$SB_DIR/creds.env" ]]; then load_creds || die "creds.env 损坏，请删除后重新执行 1) 部署"; fi
  if [[ -f "$SB_DIR/ports.env" ]]; then load_ports || die "ports.env 损坏，请删除后重新执行 1) 部署"; fi
  ensure_creds   || die "凭据生成失败"
  save_all_ports
  mk_cert        || die "证书生成失败，无法写入配置"

  # WARP 客户端起不来就立刻降级：否则配置里保留 warp 出站，而 sing-box check
  # 不校验出站可达性，用户会拿到 10 个永远连不上的节点。
  # 但降级要可恢复：ENABLE_WARP=false 一旦写进 env.conf 就再也不会重试，用户装好 warp-cli 也没救。
  if [[ "${ENABLE_WARP:-true}" != "true" && "${WARP_AUTO_DISABLED:-0}" = "1" ]]; then
    info "检测到 WARP 曾自动降级，重新尝试启用 ..."
    ENABLE_WARP=true
    if ensure_warpcli_proxy; then
      WARP_AUTO_DISABLED=0; save_env
      ok "WARP 已恢复启用"
    else
      ENABLE_WARP=false; WARP_AUTO_DISABLED=1; save_env
      warn "WARP 仍不可用，继续按 10 个直连节点部署"
    fi
  fi
  if [[ "${ENABLE_WARP:-true}" == "true" ]]; then
    if ! ensure_warpcli_proxy; then
      warn "WARP 客户端不可用，自动降级为仅直连节点"
      ENABLE_WARP=false; WARP_AUTO_DISABLED=1; save_env
    fi
  fi

  local CRT="$CERT_DIR/fullchain.pem" KEY="$CERT_DIR/key.pem"
  local tmpjson="${CONF_JSON}.tmp.$$"
  jq -n \
  --arg RS "$REALITY_SERVER" --argjson RSP "${REALITY_SERVER_PORT:-443}" --arg UID "$UUID" \
  --arg WSHOST "$WARP_SOCKS_HOST" --argjson WSPORT "$WARP_SOCKS_PORT" \
  --arg RPR "$REALITY_PRIV" --arg RPB "$REALITY_PUB" --arg SID "$REALITY_SID" \
  --arg RS_VR "$RS_VR" --arg RS_GR "$RS_GR" --arg RS_TR "$RS_TR" \
  --arg RS_VRW "$RS_VRW" --arg RS_GRW "$RS_GRW" --arg RS_TRW "$RS_TRW" \
  --arg HY2 "$HY2_PWD" --arg HY22 "$HY2_PWD2" --arg HY2O "$HY2_OBFS_PWD" \
  --arg GRPC "$GRPC_SERVICE" --arg VMWS "$VMESS_WS_PATH" --arg CRT "$CRT" --arg KEY "$KEY" \
  --arg SS2022 "$SS2022_KEY" --arg SSPWD "$SS_PWD" --arg TUICUUID "$TUIC_UUID" --arg TUICPWD "$TUIC_PWD" --arg ANYTLSPWD "$ANYTLS_PWD" \
  --argjson P1 "$PORT_VLESSR" --argjson P2 "$PORT_VLESS_GRPCR" --argjson P3 "$PORT_TROJANR" \
  --argjson P4 "$PORT_HY2" --argjson P5 "$PORT_VMESS_WS" --argjson P6 "$PORT_HY2_OBFS" \
  --argjson P7 "$PORT_SS2022" --argjson P8 "$PORT_SS" --argjson P9 "$PORT_TUIC" --argjson P10 "$PORT_ANYTLS" \
  --argjson PW1 "$PORT_VLESSR_W" --argjson PW2 "$PORT_VLESS_GRPCR_W" --argjson PW3 "$PORT_TROJANR_W" \
  --argjson PW4 "$PORT_HY2_W" --argjson PW5 "$PORT_VMESS_WS_W" --argjson PW6 "$PORT_HY2_OBFS_W" \
  --argjson PW7 "$PORT_SS2022_W" --argjson PW8 "$PORT_SS_W" --argjson PW9 "$PORT_TUIC_W" --argjson PW10 "$PORT_ANYTLS_W" \
  --arg ENABLE_WARP "$ENABLE_WARP" \
  --arg ENABLE_VLESS_REALITY "${ENABLE_VLESS_REALITY:-true}" \
  --arg ENABLE_VLESS_GRPCR "${ENABLE_VLESS_GRPCR:-true}" \
  --arg ENABLE_TROJAN_REALITY "${ENABLE_TROJAN_REALITY:-true}" \
  --arg ENABLE_HYSTERIA2 "${ENABLE_HYSTERIA2:-true}" \
  --arg ENABLE_VMESS_WS "${ENABLE_VMESS_WS:-true}" \
  --arg ENABLE_HY2_OBFS "${ENABLE_HY2_OBFS:-true}" \
  --arg ENABLE_SS2022 "${ENABLE_SS2022:-true}" \
  --arg ENABLE_SS "${ENABLE_SS:-true}" \
  --arg ENABLE_TUIC "${ENABLE_TUIC:-true}" \
  --arg ENABLE_ANYTLS "${ENABLE_ANYTLS:-true}" \
  --arg WPRIV "${WARP_PRIVATE_KEY:-}" --arg WPPUB "${WARP_PEER_PUBLIC_KEY:-}" \
  --arg WHOST "${WARP_ENDPOINT_HOST:-}" --argjson WPORT "${WARP_ENDPOINT_PORT:-0}" \
  --arg W4 "${WARP_ADDRESS_V4:-}" --arg W6 "${WARP_ADDRESS_V6:-}" \
  --argjson WR1 "${WARP_RESERVED_1:-0}" --argjson WR2 "${WARP_RESERVED_2:-0}" --argjson WR3 "${WARP_RESERVED_3:-0}" \
  '
  def inbound_vless($port; $rs): {type:"vless", listen:"::", listen_port:$port, users:[{uuid:$UID}], tls:{enabled:true, server_name:$rs, reality:{enabled:true, handshake:{server:$rs, server_port:$RSP}, private_key:$RPR, short_id:[$SID]}}};
  def inbound_vless_flow($port; $rs): {type:"vless", listen:"::", listen_port:$port, users:[{uuid:$UID, flow:"xtls-rprx-vision"}], tls:{enabled:true, server_name:$rs, reality:{enabled:true, handshake:{server:$rs, server_port:$RSP}, private_key:$RPR, short_id:[$SID]}}};
  def inbound_trojan($port; $rs): {type:"trojan", listen:"::", listen_port:$port, users:[{password:$UID}], tls:{enabled:true, server_name:$rs, reality:{enabled:true, handshake:{server:$rs, server_port:$RSP}, private_key:$RPR, short_id:[$SID]}}};
  def inbound_hy2($port): {type:"hysteria2", listen:"::", listen_port:$port, users:[{name:"hy2", password:$HY2}], tls:{enabled:true, certificate_path:$CRT, key_path:$KEY}};
  def inbound_vmess_ws($port): {type:"vmess", listen:"::", listen_port:$port, users:[{uuid:$UID}], transport:{type:"ws", path:$VMWS}};
  def inbound_hy2_obfs($port): {type:"hysteria2", listen:"::", listen_port:$port, users:[{name:"hy2", password:$HY22}], obfs:{type:"salamander", password:$HY2O}, tls:{enabled:true, certificate_path:$CRT, key_path:$KEY, alpn:["h3"]}};
  def inbound_ss2022($port): {type:"shadowsocks", listen:"::", listen_port:$port, method:"2022-blake3-aes-256-gcm", password:$SS2022};
  def inbound_ss($port): {type:"shadowsocks", listen:"::", listen_port:$port, method:"aes-256-gcm", password:$SSPWD};
  def inbound_tuic($port): {type:"tuic", listen:"::", listen_port:$port, users:[{uuid:$TUICUUID, password:$TUICPWD}], congestion_control:"bbr", tls:{enabled:true, certificate_path:$CRT, key_path:$KEY, alpn:["h3"]}};
  def inbound_anytls($port): {type:"anytls", listen:"::", listen_port:$port, users:[{name:"anytls", password:$ANYTLSPWD}], tls:{enabled:true, certificate_path:$CRT, key_path:$KEY}};

  def warp_outbound:
    {type:"socks", tag:"warp", server:$WSHOST, server_port:$WSPORT};
  def warp_tags: [
    if $ENABLE_VLESS_REALITY=="true" then "vless-reality-warp" else empty end,
    if $ENABLE_VLESS_GRPCR=="true" then "vless-grpcr-warp" else empty end,
    if $ENABLE_TROJAN_REALITY=="true" then "trojan-reality-warp" else empty end,
    if $ENABLE_HYSTERIA2=="true" then "hy2-warp" else empty end,
    if $ENABLE_VMESS_WS=="true" then "vmess-ws-warp" else empty end,
    if $ENABLE_HY2_OBFS=="true" then "hy2-obfs-warp" else empty end,
    if $ENABLE_SS2022=="true" then "ss2022-warp" else empty end,
    if $ENABLE_SS=="true" then "ss-warp" else empty end,
    if $ENABLE_TUIC=="true" then "tuic-v5-warp" else empty end,
    if $ENABLE_ANYTLS=="true" then "anytls-warp" else empty end
  ];

  {
    log:{level:"info", timestamp:true},
  dns:{ servers:[ {type:"https", tag:"dns-remote", server:"1.1.1.1", server_port:443, path:"/dns-query"}, {type:"udp", tag:"dns-local", server:"8.8.8.8"} ], strategy:"prefer_ipv4" },
  # WARP 关闭时只留 10 个直连 inbound：原来无条件写 20 条，导致提示说“只部署 10 个直连节点”，
  # 实际却生成 20 个可连节点（warp 组退化成 direct），排障时对不上。
  inbounds: (
    ([
      if $ENABLE_VLESS_REALITY=="true" then (inbound_vless_flow($P1; $RS_VR) + {tag:"vless-reality"}) else empty end,
      if $ENABLE_VLESS_GRPCR=="true" then (inbound_vless($P2; $RS_GR) + {tag:"vless-grpcr", transport:{type:"grpc", service_name:$GRPC}}) else empty end,
      if $ENABLE_TROJAN_REALITY=="true" then (inbound_trojan($P3; $RS_TR) + {tag:"trojan-reality"}) else empty end,
      if $ENABLE_HYSTERIA2=="true" then (inbound_hy2($P4) + {tag:"hy2"}) else empty end,
      if $ENABLE_VMESS_WS=="true" then (inbound_vmess_ws($P5) + {tag:"vmess-ws"}) else empty end,
      if $ENABLE_HY2_OBFS=="true" then (inbound_hy2_obfs($P6) + {tag:"hy2-obfs"}) else empty end,
      if $ENABLE_SS2022=="true" then (inbound_ss2022($P7) + {tag:"ss2022"}) else empty end,
      if $ENABLE_SS=="true" then (inbound_ss($P8) + {tag:"ss"}) else empty end,
      if $ENABLE_TUIC=="true" then (inbound_tuic($P9) + {tag:"tuic-v5"}) else empty end,
      if $ENABLE_ANYTLS=="true" then (inbound_anytls($P10) + {tag:"anytls"}) else empty end
    ]) + (if $ENABLE_WARP=="true" then [
      if $ENABLE_VLESS_REALITY=="true" then (inbound_vless_flow($PW1; $RS_VRW) + {tag:"vless-reality-warp"}) else empty end,
      if $ENABLE_VLESS_GRPCR=="true" then (inbound_vless($PW2; $RS_GRW) + {tag:"vless-grpcr-warp", transport:{type:"grpc", service_name:$GRPC}}) else empty end,
      if $ENABLE_TROJAN_REALITY=="true" then (inbound_trojan($PW3; $RS_TRW) + {tag:"trojan-reality-warp"}) else empty end,
      if $ENABLE_HYSTERIA2=="true" then (inbound_hy2($PW4) + {tag:"hy2-warp"}) else empty end,
      if $ENABLE_VMESS_WS=="true" then (inbound_vmess_ws($PW5) + {tag:"vmess-ws-warp"}) else empty end,
      if $ENABLE_HY2_OBFS=="true" then (inbound_hy2_obfs($PW6) + {tag:"hy2-obfs-warp"}) else empty end,
      if $ENABLE_SS2022=="true" then (inbound_ss2022($PW7) + {tag:"ss2022-warp"}) else empty end,
      if $ENABLE_SS=="true" then (inbound_ss($PW8) + {tag:"ss-warp"}) else empty end,
      if $ENABLE_TUIC=="true" then (inbound_tuic($PW9) + {tag:"tuic-v5-warp"}) else empty end,
      if $ENABLE_ANYTLS=="true" then (inbound_anytls($PW10) + {tag:"anytls-warp"}) else empty end
    ] else [] end)
  ),
    outbounds: (
      if $ENABLE_WARP=="true" then
        [{type:"direct", tag:"direct"}, {type:"block", tag:"block"}, warp_outbound]
      else
        [{type:"direct", tag:"direct"}, {type:"block", tag:"block"}]
      end
    ),
    route: (
      if $ENABLE_WARP=="true" then
        { default_domain_resolver:"dns-remote", rules:(
            if (warp_tags|length) > 0 then [{ inbound: warp_tags, outbound:"warp" }] else [] end
          ),
          final:"direct"
        }
      else
        # 单靠 final:"direct" 不够：sing-box 1.12+ 要求 route.default_domain_resolver 或每个出站带
        # domain_resolver，缺了在 1.13 直接 FATAL（ENABLE_DEPRECATED_MISSING_DOMAIN_RESOLVER 才能绕过）。
        { default_domain_resolver:"dns-remote", final:"direct" }
      end
    )
  }' > "$tmpjson" || { rm -f "$tmpjson"; err "生成 config.json 失败（jq 报错见上）"; return 1; }

  # 替换前先校验：坏配置不能覆盖正在使用的好配置（否则服务一重启就挂，且无备份可回滚）
  if ! "$BIN_PATH" check -c "$tmpjson" >/dev/null 2>&1; then
    err "新配置校验失败，已保留原配置：$CONF_JSON"
    "$BIN_PATH" check -c "$tmpjson" || true
    rm -f "$tmpjson"; return 1
  fi
  chmod 600 "$tmpjson" 2>/dev/null || true
  mv -f "$tmpjson" "$CONF_JSON"
  save_env
  harden_perm
}

# ===== 防火墙 =====
fw_rules(){ # 输出当前实际启用协议的 "port/proto" 列表
  local rules=()
  if [[ "${ENABLE_VLESS_REALITY:-true}" == "true" ]]; then rules+=("${PORT_VLESSR}/tcp"); fi
  if [[ "${ENABLE_VLESS_GRPCR:-true}" == "true" ]]; then rules+=("${PORT_VLESS_GRPCR}/tcp"); fi
  if [[ "${ENABLE_TROJAN_REALITY:-true}" == "true" ]]; then rules+=("${PORT_TROJANR}/tcp"); fi
  if [[ "${ENABLE_VMESS_WS:-true}" == "true" ]]; then rules+=("${PORT_VMESS_WS}/tcp"); fi
  if [[ "${ENABLE_HYSTERIA2:-true}" == "true" ]]; then rules+=("${PORT_HY2}/udp"); fi
  if [[ "${ENABLE_HY2_OBFS:-true}" == "true" ]]; then rules+=("${PORT_HY2_OBFS}/udp"); fi
  if [[ "${ENABLE_TUIC:-true}" == "true" ]]; then rules+=("${PORT_TUIC}/udp"); fi
  if [[ "${ENABLE_SS2022:-true}" == "true" ]]; then rules+=("${PORT_SS2022}/tcp" "${PORT_SS2022}/udp"); fi
  if [[ "${ENABLE_SS:-true}" == "true" ]]; then rules+=("${PORT_SS}/tcp" "${PORT_SS}/udp"); fi
  if [[ "${ENABLE_ANYTLS:-true}" == "true" ]]; then rules+=("${PORT_ANYTLS}/tcp"); fi
  if [[ "${ENABLE_WARP:-true}" == "true" ]]; then
    if [[ "${ENABLE_VLESS_REALITY:-true}" == "true" ]]; then rules+=("${PORT_VLESSR_W}/tcp"); fi
    if [[ "${ENABLE_VLESS_GRPCR:-true}" == "true" ]]; then rules+=("${PORT_VLESS_GRPCR_W}/tcp"); fi
    if [[ "${ENABLE_TROJAN_REALITY:-true}" == "true" ]]; then rules+=("${PORT_TROJANR_W}/tcp"); fi
    if [[ "${ENABLE_VMESS_WS:-true}" == "true" ]]; then rules+=("${PORT_VMESS_WS_W}/tcp"); fi
    if [[ "${ENABLE_HYSTERIA2:-true}" == "true" ]]; then rules+=("${PORT_HY2_W}/udp"); fi
    if [[ "${ENABLE_HY2_OBFS:-true}" == "true" ]]; then rules+=("${PORT_HY2_OBFS_W}/udp"); fi
    if [[ "${ENABLE_TUIC:-true}" == "true" ]]; then rules+=("${PORT_TUIC_W}/udp"); fi
    if [[ "${ENABLE_SS2022:-true}" == "true" ]]; then rules+=("${PORT_SS2022_W}/tcp" "${PORT_SS2022_W}/udp"); fi
    if [[ "${ENABLE_SS:-true}" == "true" ]]; then rules+=("${PORT_SS_W}/tcp" "${PORT_SS_W}/udp"); fi
    if [[ "${ENABLE_ANYTLS:-true}" == "true" ]]; then rules+=("${PORT_ANYTLS_W}/tcp"); fi
  fi
  if (( ${#rules[@]} > 0 )); then printf '%s\n' "${rules[@]}"; fi
}

open_firewall(){
  local rules=() r p proto fail=0
  mapfile -t rules < <(fw_rules)

  if command -v ufw >/dev/null 2>&1 && ufw status | grep -q -E "active|活跃"; then
    for r in "${rules[@]}"; do
      ufw allow "$r" >/dev/null 2>&1 || { warn "ufw 放行失败：$r"; fail=1; }
    done
    ufw reload >/dev/null 2>&1 || true

  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    systemctl enable --now firewalld >/dev/null 2>&1 || true
    for r in "${rules[@]}"; do
      firewall-cmd --permanent --add-port="$r" >/dev/null 2>&1 || { warn "firewalld 放行失败：$r"; fail=1; }
    done
    firewall-cmd --reload >/dev/null 2>&1 || true

  else
    # 容器/精简系统常常没有 iptables。不先判断的话 20 条命令会全部静默失败，
    # 函数仍返回 0，调用方的 "|| warn 放行失败" 永远不触发。
    if ! command -v iptables >/dev/null 2>&1; then
      warn "未安装 iptables/firewalld/ufw，无法自动放行端口（请在云安全组手动放行）"
      return 1
    fi
    for r in "${rules[@]}"; do
      p="${r%/*}"; proto="${r#*/}"

      # IPv4（失败要计数，不能吞掉）
      iptables -C INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null \
        || iptables -I INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null \
        || { warn "iptables 放行失败：$r"; fail=1; }

      # IPv6（关键补全，失败不致命）
      if command -v ip6tables >/dev/null 2>&1; then
        ip6tables -C INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null \
          || ip6tables -I INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null || true
      fi
    done

    # 保存（netfilter-persistent 通常会把 v4/v6 一起保存）
    command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
  fi
  (( fail == 0 )) || return 1
}

close_firewall_ports(){ # 回收旧端口规则：换端口时调用，参数为旧的 "port/proto" 列表
  local old=("$@") r p proto
  ((${#old[@]} == 0)) && return 0

  if command -v ufw >/dev/null 2>&1 && ufw status | grep -q -E "active|活跃"; then
    for r in "${old[@]}"; do ufw delete allow "$r" >/dev/null 2>&1 || true; done
    ufw reload >/dev/null 2>&1 || true

  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    for r in "${old[@]}"; do firewall-cmd --permanent --remove-port="$r" >/dev/null 2>&1 || true; done
    firewall-cmd --reload >/dev/null 2>&1 || true

  else
    for r in "${old[@]}"; do
      p="${r%/*}"; proto="${r#*/}"
      if iptables -C INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null; then
        iptables -D INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null || true
      fi
      if command -v ip6tables >/dev/null 2>&1 && ip6tables -C INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null; then
        ip6tables -D INPUT -p "$proto" --dport "$p" -j ACCEPT 2>/dev/null || true
      fi
    done
    command -v netfilter-persistent >/dev/null 2>&1 && netfilter-persistent save >/dev/null 2>&1 || true
  fi
}

# ===== 分享链接（分组输出 + 提示） =====
print_links_grouped(){
  ensure_dirs
  load_env
  # 读不到凭据/端口只回菜单：die 会 exit 整个进程，用户点个 2) 就被踢出脚本
  load_creds || { err "creds.env 缺失或损坏，请重新执行 1) 部署"; return 1; }
  load_ports || { err "ports.env 缺失或损坏，请重新执行 1) 部署"; return 1; }
  # 证书失败不能在 set -u 下崩掉：CRT_SHA256 置空，跳过 pinnedPeerCertSha256 段
  if ! mk_cert; then
    warn "证书不可用：跳过 pinnedPeerCertSha256 节点，其余链接照常输出"
    CRT_SHA256=""
  fi
  local mode="${1:-4}" ip host warp_on=0
  [[ "${ENABLE_WARP:-true}" == "true" ]] && warp_on=1
  if [[ "$mode" == "6" ]]; then
    ip="$(get_ip6 2>/dev/null || true)"
    if [[ -z "$ip" ]]; then
      warn "未检测到公网 IPv6，自动回退到 IPv4"
      ip="$(get_ip4 2>/dev/null || true)"
      mode="4"
    fi
  else
    ip="$(get_ip4 2>/dev/null || true)"
  fi
  if [[ -z "$ip" ]]; then
    err "无法确定公网地址，请设置 SBP_PUBLIC_IP / SBP_PUBLIC_IP6 后重试"
    return 1
  fi
  host="$(fmt_host_for_uri "$ip")"
  local links_direct=() links_warp=()
  # 直连节点：按 ENABLE_* 实际启用状态生成，避免配置里没有 inbound 却输出链接
  if [[ "${ENABLE_VLESS_REALITY:-true}" == "true" ]]; then
    links_direct+=("vless://${UUID}@${host}:${PORT_VLESSR}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${RS_VR}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=tcp#vless-reality")
  fi
  if [[ "${ENABLE_VLESS_GRPCR:-true}" == "true" ]]; then
    links_direct+=("vless://${UUID}@${host}:${PORT_VLESS_GRPCR}?encryption=none&security=reality&sni=${RS_GR}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=grpc&serviceName=${GRPC_SERVICE}#vless-grpc-reality")
  fi
  if [[ "${ENABLE_TROJAN_REALITY:-true}" == "true" ]]; then
    links_direct+=("trojan://${UUID}@${host}:${PORT_TROJANR}?security=reality&sni=${RS_TR}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=tcp#trojan-reality")
  fi
  if [[ "${ENABLE_HYSTERIA2:-true}" == "true" ]]; then
    links_direct+=("hy2://$(urlenc "${HY2_PWD}")@${host}:${PORT_HY2}?insecure=1&allowInsecure=1&sni=${REALITY_SERVER}#hysteria2")
  fi
  if [[ "${ENABLE_VMESS_WS:-true}" == "true" ]]; then
    # vmess 的 add 也用 host（IPv6 带 []）：裸 IPv6 在部分客户端里会被拼成错误地址
    local VMESS_JSON; VMESS_JSON=$(cat <<JSON
{"v":"2","ps":"vmess-ws","add":"${host}","port":"${PORT_VMESS_WS}","id":"${UUID}","aid":"0","net":"ws","type":"none","host":"","path":"${VMESS_WS_PATH}","tls":""}
JSON
    )
    links_direct+=("vmess://$(printf "%s" "$VMESS_JSON" | b64enc)")
  fi
  if [[ "${ENABLE_HY2_OBFS:-true}" == "true" ]]; then
    links_direct+=("hy2://$(urlenc "${HY2_PWD2}")@${host}:${PORT_HY2_OBFS}?insecure=1&allowInsecure=1&sni=${REALITY_SERVER}&alpn=h3&obfs=salamander&obfs-password=$(urlenc "${HY2_OBFS_PWD}")#hysteria2-obfs")
  fi
  if [[ "${ENABLE_SS2022:-true}" == "true" ]]; then
    links_direct+=("ss://$(printf "%s" "2022-blake3-aes-256-gcm:${SS2022_KEY}" | b64enc)@${host}:${PORT_SS2022}#ss2022")
  fi
  if [[ "${ENABLE_SS:-true}" == "true" ]]; then
    links_direct+=("ss://$(printf "%s" "aes-256-gcm:${SS_PWD}" | b64enc)@${host}:${PORT_SS}#ss")
  fi
  if [[ "${ENABLE_TUIC:-true}" == "true" ]]; then
    links_direct+=("tuic://${UUID}:$(urlenc "${UUID}")@${host}:${PORT_TUIC}?congestion_control=bbr&alpn=h3&insecure=1&allowInsecure=1&sni=${REALITY_SERVER}#tuic-v5")
  fi
  if [[ "${ENABLE_ANYTLS:-true}" == "true" ]]; then
    links_direct+=("anytls://$(urlenc "${ANYTLS_PWD}")@${host}:${PORT_ANYTLS}?insecure=1&sni=${REALITY_SERVER}#anytls")
  fi

  # WARP 节点：WARP 开启时按同一协议开关生成
  if (( warp_on == 1 )); then
    if [[ "${ENABLE_VLESS_REALITY:-true}" == "true" ]]; then
      links_warp+=("vless://${UUID}@${host}:${PORT_VLESSR_W}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${RS_VRW}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=tcp#vless-reality-warp")
    fi
    if [[ "${ENABLE_VLESS_GRPCR:-true}" == "true" ]]; then
      links_warp+=("vless://${UUID}@${host}:${PORT_VLESS_GRPCR_W}?encryption=none&security=reality&sni=${RS_GRW}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=grpc&serviceName=${GRPC_SERVICE}#vless-grpc-reality-warp")
    fi
    if [[ "${ENABLE_TROJAN_REALITY:-true}" == "true" ]]; then
      links_warp+=("trojan://${UUID}@${host}:${PORT_TROJANR_W}?security=reality&sni=${RS_TRW}&fp=chrome&pbk=${REALITY_PUB}&sid=${REALITY_SID}&type=tcp#trojan-reality-warp")
    fi
    if [[ "${ENABLE_HYSTERIA2:-true}" == "true" ]]; then
      links_warp+=("hy2://$(urlenc "${HY2_PWD}")@${host}:${PORT_HY2_W}?insecure=1&allowInsecure=1&sni=${REALITY_SERVER}#hysteria2-warp")
    fi
    if [[ "${ENABLE_VMESS_WS:-true}" == "true" ]]; then
      local VMESS_JSON_W; VMESS_JSON_W=$(cat <<JSON
{"v":"2","ps":"vmess-ws-warp","add":"${host}","port":"${PORT_VMESS_WS_W}","id":"${UUID}","aid":"0","net":"ws","type":"none","host":"","path":"${VMESS_WS_PATH}","tls":""}
JSON
      )
      links_warp+=("vmess://$(printf "%s" "$VMESS_JSON_W" | b64enc)")
    fi
    if [[ "${ENABLE_HY2_OBFS:-true}" == "true" ]]; then
      links_warp+=("hy2://$(urlenc "${HY2_PWD2}")@${host}:${PORT_HY2_OBFS_W}?insecure=1&allowInsecure=1&sni=${REALITY_SERVER}&alpn=h3&obfs=salamander&obfs-password=$(urlenc "${HY2_OBFS_PWD}")#hysteria2-obfs-warp")
    fi
    if [[ "${ENABLE_SS2022:-true}" == "true" ]]; then
      links_warp+=("ss://$(printf "%s" "2022-blake3-aes-256-gcm:${SS2022_KEY}" | b64enc)@${host}:${PORT_SS2022_W}#ss2022-warp")
    fi
    if [[ "${ENABLE_SS:-true}" == "true" ]]; then
      links_warp+=("ss://$(printf "%s" "aes-256-gcm:${SS_PWD}" | b64enc)@${host}:${PORT_SS_W}#ss-warp")
    fi
    if [[ "${ENABLE_TUIC:-true}" == "true" ]]; then
      links_warp+=("tuic://${UUID}:$(urlenc "${UUID}")@${host}:${PORT_TUIC_W}?congestion_control=bbr&alpn=h3&insecure=1&allowInsecure=1&sni=${REALITY_SERVER}#tuic-v5-warp")
    fi
    if [[ "${ENABLE_ANYTLS:-true}" == "true" ]]; then
      links_warp+=("anytls://$(urlenc "${ANYTLS_PWD}")@${host}:${PORT_ANYTLS_W}?insecure=1&sni=${REALITY_SERVER}#anytls-warp")
    fi
  fi

  local total=$(( ${#links_direct[@]} + ${#links_warp[@]} ))
  echo -e "${C_BLUE}${C_BOLD}分享链接（${total} 个）${C_RESET}"
  hr
  echo -e "${C_CYAN}${C_BOLD}【直连节点（${#links_direct[@]}）】${C_RESET}"
  for l in "${links_direct[@]}"; do echo "  $l"; done
  hr
  if (( warp_on == 1 )); then
    echo -e "${C_CYAN}${C_BOLD}【WARP 节点（${#links_warp[@]}）】${C_RESET}"
    echo -e "${C_DIM}说明：带 -warp 的节点走 Cloudflare WARP 出口，流媒体解锁更友好${C_RESET}"
    for l in "${links_warp[@]}"; do echo "  $l"; done
    hr
  else
    echo -e "${C_DIM}WARP 已关闭：只输出已启用的直连节点${C_RESET}"
    hr
  fi
  if [[ -n "${CRT_SHA256:-}" && "${ENABLE_HYSTERIA2:-true}" == "true" ]]; then
    echo -e "${C_YELLOW}📌 如果客户端的 hysteria2 已移除 allowInsecure（如 v2rayN / Xray-core 新版本），${C_RESET}"
    echo -e "${C_YELLOW}   请改用以下 pinnedPeerCertSha256 节点：${C_RESET}"
    echo "  hy2://$(urlenc "${HY2_PWD}")@${host}:${PORT_HY2}?sni=${REALITY_SERVER}&pcs=${CRT_SHA256}#hysteria2-pinnedPeerCertSha256"
    if (( warp_on == 1 )); then
      echo "  hy2://$(urlenc "${HY2_PWD}")@${host}:${PORT_HY2_W}?sni=${REALITY_SERVER}&pcs=${CRT_SHA256}#hysteria2-warp-pinnedPeerCertSha256"
    fi
  fi
  hr
}

# ===== BBR =====
enable_bbr(){
  if sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr; then
    info "BBR 已启用"
    return 0
  fi
  if ! sysctl net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -qw bbr; then
    err "内核未提供 bbr（net.ipv4.tcp_available_congestion_control 不含 bbr）"
    return 1
  fi
  {
    echo "net.core.default_qdisc=fq"
    echo "net.ipv4.tcp_congestion_control=bbr"
  } > /etc/sysctl.d/99-bbr.conf || { err "写入 /etc/sysctl.d/99-bbr.conf 失败"; return 1; }
  sysctl --system >/dev/null 2>&1 || { err "sysctl --system 执行失败"; return 1; }
  if ! sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -qw bbr; then
    err "配置已写入，但当前拥塞控制未生效（请检查内核/启动参数）"
    return 1
  fi
  info "BBR 已启用并验证生效"
}

# ===== 显示状态与 banner =====
sb_service_state(){
  systemctl is-active --quiet "${SYSTEMD_SERVICE:-sing-box.service}" && echo -e "${C_GREEN}运行中${C_RESET}" || echo -e "${C_RED}未运行/未安装${C_RESET}"
}
bbr_state(){
  sysctl net.ipv4.tcp_congestion_control 2>/dev/null | grep -q bbr && echo -e "${C_GREEN}已启用 BBR${C_RESET}" || echo -e "${C_RED}未启用 BBR${C_RESET}"
}

banner(){
  clear >/dev/null 2>&1 || true
  hr
  echo -e " ${C_CYAN}🚀 ${SCRIPT_NAME} ${SCRIPT_VERSION} 🚀${C_RESET}"
  echo -e "${C_CYAN} 脚本更新地址: ${SBP_REPO_URL}${C_RESET}"

  hr
  echo -e "系统加速状态：$(bbr_state)"
  echo -e "Sing-Box 启动状态：$(sb_service_state)"
  hr
  echo -e "  ${C_BLUE}1)${C_RESET} 安装/部署（按已启用协议与 WARP 可用性）"
  echo -e "  ${C_GREEN}2)${C_RESET} 查看分享链接（IPv4）"
  echo -e "  ${C_GREEN}6)${C_RESET} 查看分享链接（IPv6）"
  echo -e "  ${C_GREEN}3)${C_RESET} 重启服务"
  echo -e "  ${C_GREEN}4)${C_RESET} 一键更换所有端口"
  echo -e "  ${C_GREEN}5)${C_RESET} 一键开启 BBR"
  echo -e "  ${C_RED}8)${C_RESET} 卸载"
  echo -e "  ${C_RED}0)${C_RESET} 退出"
  hr
}

# ===== 业务流程 =====
# 重启后统一验活：只看 systemctl restart 的退出码不够，服务可能起来后立刻崩
wait_active(){
  sleep 1
  systemctl is-active --quiet "${SYSTEMD_SERVICE}" || {
    err "服务未处于运行状态：journalctl -u ${SYSTEMD_SERVICE} -n 50"
    return 1
  }
}
restart_service(){
  systemctl restart "${SYSTEMD_SERVICE}" || { err "重启失败：journalctl -u ${SYSTEMD_SERVICE} -n 50"; return 1; }
  wait_active || return 1
  systemctl --no-pager status "${SYSTEMD_SERVICE}" | sed -n '1,6p' || true
}

rotate_ports(){
  ensure_installed_or_hint || return 0
  load_ports || true
  local old_rules=()
  mapfile -t old_rules < <(fw_rules)   # 先记下旧端口，稍后回收防火墙规则
  rand_ports_reset

  # 清空 20 项端口变量，触发重新分配不重复端口
  PORT_VLESSR=""; PORT_VLESS_GRPCR=""; PORT_TROJANR=""; PORT_HY2=""; PORT_VMESS_WS=""
  PORT_HY2_OBFS=""; PORT_SS2022=""; PORT_SS=""; PORT_TUIC=""; PORT_ANYTLS=""
  PORT_VLESSR_W=""; PORT_VLESS_GRPCR_W=""; PORT_TROJANR_W=""; PORT_HY2_W=""; PORT_VMESS_WS_W=""
  PORT_HY2_OBFS_W=""; PORT_SS2022_W=""; PORT_SS_W=""; PORT_TUIC_W=""; PORT_ANYTLS_W=""

  save_all_ports          # 重新生成并保存 20 个不重复端口
  # write_config 内部会校验新配置，失败时原 config.json 保持不变
  write_config || die "生成新配置失败，端口未更换（原配置保持不变）"
  close_firewall_ports "${old_rules[@]}"   # 回收旧端口规则（原来只增不减）
  open_firewall  || warn "防火墙放行失败，请手动放行新端口"
  systemctl restart "${SYSTEMD_SERVICE}" || { err "重启失败：journalctl -u ${SYSTEMD_SERVICE} -n 50"; return 1; }
  wait_active || return 1

  info "已更换端口并重启。"
  read -p "回车返回..." _ || true
}


uninstall_all(){
  # 防误删：路径规范化后必须仍位于 /opt/ 和 /var/lib/ 预期目录
  local sb_real root_real
  sb_real="$(realpath -m "$SB_DIR" 2>/dev/null || printf '%s' "$SB_DIR")"
  root_real="$(realpath -m "${SBP_ROOT:-/var/lib/sing-box-plus}" 2>/dev/null || printf '%s' "${SBP_ROOT:-/var/lib/sing-box-plus}")"
  [[ "$sb_real" == /opt/* && "$sb_real" != "/opt" ]] || die "拒绝删除非预期路径：$SB_DIR"
  [[ "$root_real" == /var/lib/* && "$root_real" != "/var/lib" ]] || die "拒绝删除非预期路径：${SBP_ROOT:-}"

  systemctl stop    "${SYSTEMD_SERVICE}" >/dev/null 2>&1 || true
  systemctl disable "${SYSTEMD_SERVICE}" >/dev/null 2>&1 || true
  rm -f "/etc/systemd/system/${SYSTEMD_SERVICE}"
  systemctl daemon-reload 2>/dev/null || true

  # 本脚本部署时会启用的 WARP 客户端与其注册信息
  # 顺序很关键：必须先 delete 注册（需要 warp-svc 在跑），再 stop/disable，否则注册信息残留
  command -v warp-cli >/dev/null 2>&1 && warp-cli registration delete >/dev/null 2>&1 || true
  systemctl stop    warp-svc >/dev/null 2>&1 || true
  systemctl disable warp-svc >/dev/null 2>&1 || true

  rm -f  /usr/local/bin/wgcf
  rm -f  /etc/sysctl.d/99-bbr.conf
  rm -rf "$SB_DIR"
  # 引导模块的二进制目录与依赖哨兵：不清会导致重装跳过依赖检查、继续命中旧 jq
  rm -rf "$SBP_ROOT"

  echo -e "${C_GREEN}已卸载并清理完成。${C_RESET}"
  exit 0
}

ensure_installed_or_hint(){
  if [[ ! -f "$CONF_JSON" ]]; then
    warn "尚未安装，请先选择 1) 安装/部署"
    return 1
  fi
  return 0
}

# ===== 菜单 =====
menu(){
  while :; do
    banner
    # stdin 结束（管道 / 非交互 / Ctrl-D）直接退出。
    # 原来落到 *) 再递归调用 menu：EOF 时立即重读，形成无限递归直到栈溢出。
    read -rp "选择: " op || exit 0
    case "${op:-}" in
    1)
      sbp_bootstrap                                   # 依赖 / 二进制回退
      echo -e "${C_BLUE}[信息] 正在检查 sing-box 安装状态...${C_RESET}"
      # 任何一步失败都中止，不再带着半成品打印“部署完成”
      install_singbox        || die "sing-box 安装失败，部署中止"
      load_env || true                                 # 先加载已有开关，避免 precheck 覆盖 env.conf
      precheck_warp_support  || true                  # 无 deb/rpm 系包管理器时自动关闭 WARP
      write_config           || die "生成 config.json 失败，部署中止"
      write_systemd          || die "写入 systemd 服务失败，部署中止"
      open_firewall          || warn "防火墙放行失败，请手动放行端口"
      systemctl restart "${SYSTEMD_SERVICE}" || {
        err "服务启动失败：journalctl -u ${SYSTEMD_SERVICE} -n 50"
        read -rp "回车返回..." _ || true; continue
      }
      wait_active || { read -rp "回车返回..." _ || true; continue; }
      _nodes="$(jq '.inbounds|length' "$CONF_JSON" 2>/dev/null || echo '')"
      echo; echo -e "${C_BOLD}${C_GREEN}★ 部署完成（${_nodes:-?} 节点）${C_RESET}"; echo
      print_links_grouped
      exit $?
      ;;
    2) if ensure_installed_or_hint; then print_links_grouped 4; exit $?; fi ;;
    6) if ensure_installed_or_hint; then print_links_grouped 6; exit $?; fi ;;
    3) if ensure_installed_or_hint; then restart_service; fi
       read -rp "回车返回..." _ || exit 0 ;;
    4) if ensure_installed_or_hint; then rotate_ports; fi ;;
    5) enable_bbr
       read -rp "回车返回..." _ || exit 0 ;;
    8) uninstall_all ;;
    0) exit 0 ;;
    *) ;;
    esac
  done
}

# ===== 入口 =====
# 全局互斥：两个终端同时跑脚本会各生成一套端口/凭据，互相覆盖配置文件，服务状态与文件不一致
SBP_LOCK_FILE="/var/lock/sing-box-pro.lock"
if command -v flock >/dev/null 2>&1; then
  if exec 9>"$SBP_LOCK_FILE"; then
    flock -n 9 || { err "另一个实例正在运行（锁：${SBP_LOCK_FILE}），请等待其结束后重试"; exit 1; }
  else
    warn "无法创建锁文件 ${SBP_LOCK_FILE}，跳过并发保护"
  fi
fi
menu
