#!/usr/bin/env bash
# 把 4 组上游资产镜像到 tulkun001/Sing-Box-Pro 的对应 Release tag
set -Eeuo pipefail

OWNER=tulkun001; REPO=Sing-Box-Pro; SLUG=$OWNER/$REPO
TOKEN=${SBP_GH_TOKEN:-$(tr -d ' \r\n\t' </opt/sing-box/gh_token)}
API="https://api.github.com/repos/$SLUG"
UP="https://uploads.github.com/repos/$SLUG"
UA="sbp-mirror/1.0"
D=/tmp/sbp-mirror/dist; mkdir -p "$D"

get(){  curl -fsSL -A "$UA" -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" "$@"; }
post(){ curl -fsSL -A "$UA" -X POST -H "Authorization: Bearer $TOKEN" -H "Accept: application/vnd.github+json" -H "X-GitHub-Api-Version: 2022-11-28" "$@"; }
dl(){   # dl <url> <filename>
  local url="$1" fn="$2"
  if [ "${SKIP_DL:-0}" = "1" ] && [ -s "$D/$fn" ]; then
    printf '  [skip] %-40s %s bytes（已存在）\n' "$fn" "$(stat -c%s "$D/$fn")" >&2; return 0
  fi
  curl -fsSL --retry 3 --connect-timeout 15 -A "$UA" -o "$D/$fn" "$url"
  printf '  [dl] %-40s %s bytes\n' "$fn" "$(stat -c%s "$D/$fn")" >&2
}

echo "=== 1) 下载上游资产 ==="
SBV=1.13.7
for a in amd64 arm64 armv7 386; do
  dl "https://github.com/SagerNet/sing-box/releases/download/v${SBV}/sing-box-${SBV}-linux-${a}.tar.gz" "sing-box-${SBV}-linux-${a}.tar.gz"
done
JV=1.7.1
declare -A JQMAP=( [amd64]=amd64 [arm64]=arm64 [armv7]=armhf [386]=i386 )
for k in amd64 arm64 armv7 386; do
  dl "https://github.com/jqlang/jq/releases/download/jq-${JV}/jq-linux-${JQMAP[$k]}" "jq-linux-${k}"
done
WV=2.3.1
for a in amd64 arm64 armv7 386; do
  dl "https://github.com/ViRb3/wgcf/releases/download/v${WV}/wgcf_${WV}_linux_${a}" "wgcf_linux_${a}"
done
CFV=2026.8.2115.0
dl "https://pkg.cloudflareclient.com/pool/jammy/main/c/cloudflare-warp/cloudflare-warp_${CFV}_amd64.deb" "cloudflare-warp_amd64.deb"
dl "https://pkg.cloudflareclient.com/pool/jammy/main/c/cloudflare-warp/cloudflare-warp_${CFV}_arm64.deb" "cloudflare-warp_arm64.deb"
dl "https://pkg.cloudflareclient.com/rpm/x86_64/cloudflare-warp-${CFV}-1.el10.x86_64.rpm"      "cloudflare-warp_amd64.rpm"
dl "https://pkg.cloudflareclient.com/rpm/aarch64/cloudflare-warp-${CFV}-1.el10.aarch64.rpm"    "cloudflare-warp_arm64.rpm"

echo "=== 2) 校验 ==="
for f in "$D"/sing-box-*.tar.gz; do
  tar -tzf "$f" > /tmp/sb_list.txt 2>/dev/null || { echo "  [BAD] $f 不是有效 tar.gz"; exit 1; }
  grep -qE '/sing-box$' /tmp/sb_list.txt && echo "  [ok] $(basename "$f") 含 sing-box" || { echo "  [BAD] $f 无 sing-box"; exit 1; }
done
for f in "$D"/jq-linux-* "$D"/wgcf_linux_*; do
  file -b "$f" | grep -qi '^ELF' && echo "  [ok] $(basename "$f") ELF" || { echo "  [BAD] $f 非 ELF"; exit 1; }
done
for f in "$D"/*.deb; do echo "  [ok] $(basename "$f"): $(dpkg-deb -f "$f" Package Version Architecture | tr '\n' ' ')"; done
for f in "$D"/*.rpm; do echo "  [ok] $(basename "$f"): $(file -b "$f" | cut -c1-46)"; done

echo "=== 3) 创建/复用 Release ==="
mk_rel(){ # mk_rel <tag> <body>
  local tag="$1" body="$2" id
  id=$(get "$API/releases/tags/$tag" 2>/dev/null | jq -r '.id // empty' || true)
  if [ -z "$id" ]; then
    id=$(post "$API/releases" --data "$(jq -nc --arg t "$tag" --arg b "$body" '{tag_name:$t,name:$t,body:$b,draft:false,prerelease:false}')" | jq -r '.id')
    echo "  [new] $tag -> id=$id" >&2
  else
    echo "  [exists] $tag -> id=$id" >&2
  fi
  printf '%s' "$id"
}
ID_SB=$(mk_rel v1.13.7 "sing-box ${SBV} 静态资产镜像，供 sing-box-pro.sh 二进制模式下载。来源：upstream release v${SBV}。")
ID_JQ=$(mk_rel jq-1.7.1 "jq 1.7.1 静态二进制镜像（armv7 使用上游 armhf 构建，386 使用 i386 构建）。")
ID_WG=$(mk_rel wgcf "wgcf ${WV} 静态二进制镜像（历史兼容分支使用）。")
ID_WA=$(mk_rel warp "cloudflare-warp ${CFV} 安装包镜像（deb/rpm，amd64/arm64），供 warp-cli proxy 模式安装。")

echo "=== 4) 上传资产 ==="
upload(){ # upload <release_id> <file>
  local id="$1" f="$2" name aid out
  name=$(basename "$f")
  aid=$(get "$API/releases/$id/assets" | jq -r --arg n "$name" '.[]|select(.name==$n)|.id' | head -n1)
  if [ -n "$aid" ] && [ "$aid" != "null" ]; then
    curl -fsS -A "$UA" -X DELETE -H "Authorization: Bearer $TOKEN" "$API/releases/assets/$aid" >/dev/null
    echo "  [del] 旧同名资产 $name"
  fi
  # uploads.github.com 在部分出口上会把 curl 的 --data-binary 判成
  # 400 "Multipart form data required"、multipart 又报 422 "Bad Size"（2026-11 实测），
  # 因此改用 Python 直接发 raw octet-stream body。
  out=$(python3 /tmp/sbp-mirror/gh-upload.py "$id" "$f" "$name" 2>&1) || true
  printf '  %-58s %s\n' "$name" "$out"
}

for a in amd64 arm64 armv7 386; do upload "$ID_SB" "$D/sing-box-${SBV}-linux-${a}.tar.gz"; done
for k in amd64 arm64 armv7 386; do upload "$ID_JQ" "$D/jq-linux-${k}"; done
for a in amd64 arm64 armv7 386; do upload "$ID_WG" "$D/wgcf_linux_${a}"; done
for f in "$D"/cloudflare-warp_*.deb "$D"/cloudflare-warp_*.rpm; do upload "$ID_WA" "$f"; done

echo "=== 5) 回读校验（带令牌 HEAD） ==="
for row in $(get "$API/releases" | jq -r '.[] | .tag_name as $t | .assets[] | "\($t) \(.name) \(.browser_download_url)"'); do
  set -- $row
  code=$(curl -sIL -A "$UA" --max-time 25 -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$3")
  printf '  %-10s %-40s HTTP=%s\n' "$1" "$2" "$code"
done
echo "=== DONE ==="
