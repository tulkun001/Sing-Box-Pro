#!/usr/bin/env bash
# ============================================================
#  Sing-Box-Pro 一键安装入口
#  Repo: https://github.com/tulkun001/Sing-Box-Pro
#  用法：
#    curl -fsSL -o install.sh https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/install.sh \
#      && bash install.sh
#  说明：本文件只负责把主脚本拉到当前目录（同名 sing-box-pro.sh）后执行，
#        之后可直接 `bash sing-box-pro.sh` 反复进入管理菜单。
# ============================================================
set -Eeuo pipefail

REPO_OWNER="${SBP_REPO_OWNER:-tulkun001}"
REPO_NAME="${SBP_REPO_NAME:-Sing-Box-Pro}"
BRANCH="${SBP_BRANCH:-main}"
RAW="https://raw.githubusercontent.com/${REPO_OWNER}/${REPO_NAME}/${BRANCH}"
OUT="${SBP_LOCAL_NAME:-sing-box-pro.sh}"

echo "[信息] 仓库：https://github.com/${REPO_OWNER}/${REPO_NAME}"
echo "[信息] 下载主脚本 -> ${PWD}/${OUT}"

if command -v curl >/dev/null 2>&1; then
  curl -fsSL --retry 2 --connect-timeout 10 -o "$OUT" "${RAW}/sing-box-pro.sh"
elif command -v wget >/dev/null 2>&1; then
  wget -qO "$OUT" "${RAW}/sing-box-pro.sh"
else
  echo "[错误] 缺少 curl/wget，无法下载主脚本" >&2
  echo "[提示] 期望地址：${RAW}/sing-box-pro.sh" >&2
  exit 1
fi

chmod +x "$OUT" 2>/dev/null || true
exec bash "$OUT" "$@"
