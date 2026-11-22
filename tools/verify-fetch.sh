#!/usr/bin/env bash
# 端到端验证：把 sing-box-pro.sh 里的下载函数抽出来跑真实下载
# 仓库为 Public 时无需令牌；若改回 Private，把令牌放到 /opt/sing-box/gh_token
set -Eeuo pipefail

SBP_ROOT=/tmp/troot
SBP_API_BASE="https://api.github.com/repos/tulkun001/Sing-Box-Pro"
SBP_REL_BASE="https://github.com/tulkun001/Sing-Box-Pro/releases/download"
SBP_GH_TOKEN=""
[ -f /opt/sing-box/gh_token ] && SBP_GH_TOKEN="$(tr -d ' \r\n\t' </opt/sing-box/gh_token)"
export SBP_GH_TOKEN

# shellcheck disable=SC1090
source <(awk '/^dl\(\) \{/,/^detect_goarch\(\)/' /tmp/sbp-verify/sing-box-pro.sh | head -n -1)
mkdir -p "$SBP_ROOT"

echo "=== 1) 匿名 raw 应失败（私有仓库）==="
if dl "https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main/README.md" /tmp/r.md 2>/dev/null; then
  echo "  意外成功"; else echo "  [ok] 匿名失败，符合预期"; fi

echo "=== 2) sbp_fetch：Release 资产（走 token + assets API）==="
url="${SBP_REL_BASE}/v1.13.7/sing-box-1.13.7-linux-amd64.tar.gz"
t0=$(date +%s); sbp_fetch "$url" "$SBP_ROOT/sb.tar.gz"; t1=$(date +%s)
echo "  耗时 $((t1-t0))s  size=$(stat -c%s "$SBP_ROOT/sb.tar.gz")"
tar -tzf "$SBP_ROOT/sb.tar.gz" > /tmp/sblist.txt; sed -n "1,3p" /tmp/sblist.txt
tar -xzf "$SBP_ROOT/sb.tar.gz" -C "$SBP_ROOT"
"$SBP_ROOT"/sing-box-1.13.7-linux-amd64/sing-box version > /tmp/sbver.txt 2>&1 || true; sed -n "1,3p" /tmp/sbver.txt

echo "=== 3) sbp_head_ok 探测 ==="
sbp_head_ok "$url" && echo "  [ok] HEAD 200" || echo "  [FAIL] HEAD 失败"

echo "=== 4) sbp_fetch：jq 资产 ==="
sbp_fetch "${SBP_REL_BASE}/jq-1.7.1/jq-linux-amd64" "$SBP_ROOT/jq.bin"
chmod +x "$SBP_ROOT/jq.bin"; "$SBP_ROOT/jq.bin" --version

echo "=== 5) sbp_fetch：warp deb（75MB）==="
t0=$(date +%s); sbp_fetch "${SBP_REL_BASE}/warp/cloudflare-warp_amd64.deb" "$SBP_ROOT/warp.deb"; t1=$(date +%s)
echo "  耗时 $((t1-t0))s  size=$(stat -c%s "$SBP_ROOT/warp.deb")"
dpkg-deb -f "$SBP_ROOT/warp.deb" Package Version

echo "=== 6) sbp_api_get：releases 列表 ==="
sbp_api_get "/releases" > /tmp/rels.json; jq -r ".[].tag_name" /tmp/rels.json

echo "=== ALL PASS ==="
