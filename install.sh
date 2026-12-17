#!/usr/bin/env bash
# ============================================================
#  Sing-Box-Pro 一键安装入口
#  Repo: https://github.com/tulkun001/Sing-Box-Pro
#  用法（仓库 Public）：
#    curl -fsSL -o install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh \
#      && bash install.sh
#  用法（若仓库改回 Private，可选只读令牌兜底）：
#    SBP_GH_TOKEN=gho_xxx bash install.sh
#  说明：本文件只负责把主脚本拉到当前目录（同名 sing-box-pro.sh）后执行，
#        之后可直接 `bash sing-box-pro.sh` 反复进入管理菜单。
# ============================================================
set -Eeuo pipefail

REPO_OWNER="${SBP_REPO_OWNER:-tulkun001}"
REPO_NAME="${SBP_REPO_NAME:-Sing-Box-Pro}"
BRANCH="${SBP_BRANCH:-main}"
SLUG="${REPO_OWNER}/${REPO_NAME}"
RAW="https://raw.githubusercontent.com/${SLUG}/${BRANCH}"
OUT="${SBP_LOCAL_NAME:-sing-box-pro.sh}"

# 令牌：环境变量 → /opt/sing-box/gh_token → /var/lib/sing-box-plus/gh_token
gh_token() {
  local t="${SBP_GH_TOKEN:-}" f
  if [ -z "$t" ]; then
    for f in /opt/sing-box/gh_token "/var/lib/sing-box-plus/gh_token"; do
      if [ -r "$f" ]; then t="$(tr -d ' \r\n\t' < "$f" 2>/dev/null || true)"; fi
      [ -n "$t" ] && break
    done
  fi
  printf '%s' "$t"
}

echo "[信息] 仓库：https://github.com/${SLUG}"
echo "[信息] 下载主脚本 -> ${PWD}/${OUT}"

fetch() { # fetch <URL>：匿名直链优先；失败且本机有令牌时走 GitHub API（私有仓库）
  local url="$1" tok cfg
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 2 --connect-timeout 10 --max-time 600 -o "$OUT" "$url" 2>/dev/null && return 0
    tok="$(gh_token)"; [ -n "$tok" ] || return 1
    cfg="$(mktemp)" || return 1
    printf 'header = "Authorization: Bearer %s"\n' "$tok" > "$cfg"
    local rc=0
    curl -fsSL --retry 2 --connect-timeout 10 --max-time 600 -o "$OUT" \
      --config "$cfg" \
      -H "Accept: application/vnd.github.raw" \
      -H "X-GitHub-Api-Version: 2022-11-28" \
      "https://api.github.com/repos/${SLUG}/contents/sing-box-pro.sh?ref=${BRANCH}" || rc=$?
    rm -f "$cfg"
    return $rc
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$OUT" --timeout=30 --tries=2 "$url" 2>/dev/null && return 0
    tok="$(gh_token)"; [ -n "$tok" ] || return 1
    wget -qO "$OUT" --timeout=30 --tries=2 \
      --header="Authorization: Bearer ${tok}" \
      --header="Accept: application/vnd.github.raw" \
      --header="X-GitHub-Api-Version: 2022-11-28" \
      "https://api.github.com/repos/${SLUG}/contents/sing-box-pro.sh?ref=${BRANCH}"
  else
    echo "[错误] 缺少 curl/wget，无法下载主脚本" >&2
    echo "[提示] 期望地址：${RAW}/sing-box-pro.sh" >&2
    return 1
  fi
}

if ! fetch "${RAW}/sing-box-pro.sh"; then
  echo "[错误] 下载主脚本失败：${RAW}/sing-box-pro.sh" >&2
  echo "[提示] 若仓库为 Private，请先提供只读令牌（任选其一）：" >&2
  echo "        export SBP_GH_TOKEN=gho_xxx" >&2
  echo "        printf '%s' 'gho_xxx' > /opt/sing-box/gh_token && chmod 600 /opt/sing-box/gh_token" >&2
  exit 1
fi

chmod +x "$OUT" 2>/dev/null || true
exec bash "$OUT" "$@"
