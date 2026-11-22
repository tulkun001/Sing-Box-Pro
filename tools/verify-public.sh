#!/usr/bin/env bash
# 仓库转 Public 后的匿名可达性验证（不带任何令牌）
set -uo pipefail
RAW="https://raw.githubusercontent.com/tulkun001/Sing-Box-Pro/main"
REL="https://github.com/tulkun001/Sing-Box-Pro/releases/download"
API="https://api.github.com/repos/tulkun001/Sing-Box-Pro"

echo "=== 0) 令牌文件状态（应已移走）==="
ls -l /opt/sing-box/gh_token 2>&1 | tail -1

echo "=== 1) 匿名 raw 文件 ==="
for f in README.md sing-box-pro.sh install.sh docs/MIRROR.md docs/CHANGES.md; do
  printf '  %-24s ' "$f"
  curl -sS -o /dev/null -w 'HTTP=%{http_code} size=%{size_download}\n' --max-time 25 "$RAW/$f"
done

echo "=== 2) 匿名 API ==="
printf '  repo: '; curl -sS -o /tmp/repo.json -w 'HTTP=%{http_code}\n' --max-time 25 "$API"
python3 - <<'PY'
import json
d = json.load(open('/tmp/repo.json'))
print(f"  private={d['private']} visibility={d['visibility']} default_branch={d['default_branch']}")
PY

echo "=== 3) 16 个资产匿名 HEAD 比对（API 报告大小 vs 实际 content-length）==="
curl -sS --max-time 25 "$API/releases" > /tmp/rels.json
python3 - <<'PY'
import json, urllib.request
rels = json.load(open('/tmp/rels.json'))
bad = 0
for r in rels:
    tag = r['tag_name']
    for a in r['assets']:
        url = a['browser_download_url']
        req = urllib.request.Request(url, method='HEAD', headers={'User-Agent': 'sbp-verify/1.0'})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp:
                cl = int(resp.headers.get('Content-Length', -1))
                ok = (cl == a['size'])
                print(f"  [{'ok' if ok else 'MISMATCH'}] {tag:9s} {a['name']:34s} api={a['size']:>9} http={cl:>9}")
                if not ok:
                    bad += 1
        except Exception as e:
            print(f"  [FAIL] {tag:9s} {a['name']:34s} {e}")
            bad += 1
print(f"  ---- 不一致 {bad} 项 ----")
PY

echo "=== 4) 匿名全量下载抽样 ==="
curl -sSL -o /tmp/a1.bin -w '  sing-box amd64: HTTP=%{http_code} size=%{size_download}\n' --max-time 120 "$REL/v1.13.7/sing-box-1.13.7-linux-amd64.tar.gz"
curl -sSL -o /tmp/a2.bin -w '  jq amd64:       HTTP=%{http_code} size=%{size_download}\n' --max-time 120 "$REL/jq-1.7.1/jq-linux-amd64"
curl -sSL -o /tmp/a3.bin -w '  wgcf amd64:     HTTP=%{http_code} size=%{size_download}\n' --max-time 120 "$REL/wgcf/wgcf_linux_amd64"
curl -sSL -o /tmp/a4.bin -w '  warp deb:       HTTP=%{http_code} size=%{size_download}\n' --max-time 180 "$REL/warp/cloudflare-warp_amd64.deb"
echo "  --- 文件类型 ---"
file /tmp/a1.bin /tmp/a2.bin /tmp/a3.bin /tmp/a4.bin | sed 's|/tmp/||'
dpkg-deb -f /tmp/a4.bin Package Version

echo "=== 5) 脚本自身无令牌走匿名直链（sbp_fetch）==="
SBP_ROOT=/tmp/troot2
SBP_API_BASE="$API"
SBP_REL_BASE="$REL"
SBP_GH_TOKEN=""
export SBP_GH_TOKEN
# shellcheck disable=SC1090
source <(awk '/^dl\(\) \{/,/^detect_goarch\(\)/' /tmp/sbp-verify/sing-box-pro.sh | head -n -1)
mkdir -p "$SBP_ROOT"
url="${SBP_REL_BASE}/v1.13.7/sing-box-1.13.7-linux-amd64.tar.gz"
t0=$(date +%s); sbp_fetch "$url" "$SBP_ROOT/sb.tar.gz"; t1=$(date +%s)
echo "  下载耗时 $((t1-t0))s size=$(stat -c%s "$SBP_ROOT/sb.tar.gz")"
sbp_head_ok "$url" && echo "  sbp_head_ok: 通过（匿名 HEAD 生效）" || echo "  sbp_head_ok: 失败"
tar -tzf "$SBP_ROOT/sb.tar.gz" > /tmp/sblist2.txt; sed -n '1,4p' /tmp/sblist2.txt

echo "=== DONE ==="
