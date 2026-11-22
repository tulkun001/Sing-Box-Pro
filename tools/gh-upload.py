#!/usr/bin/env python3
# GitHub Release 资产上传（raw octet-stream body），绕开 curl 在部分出口上被
# uploads.github.com 判成 "Multipart form data required" 的问题。
# 用法：gh-upload.py <release_id> <file_path> <asset_name>
import json
import os
import sys
import urllib.error
import urllib.request

OWNER, REPO = "tulkun001", "Sing-Box-Pro"
TOKEN_CANDIDATES = (
    os.environ.get("SBP_GH_TOKEN", ""),
    "/opt/sing-box/gh_token",
)


def read_token() -> str:
    for c in TOKEN_CANDIDATES:
        if c and os.path.isfile(c):
            return open(c).read().strip()
        if c and not c.startswith("/"):
            return c
    raise SystemExit("no GitHub token found (SBP_GH_TOKEN or /opt/sing-box/gh_token)")


def main() -> int:
    if len(sys.argv) != 4:
        print("usage: gh-upload.py <release_id> <file> <asset_name>", file=sys.stderr)
        return 2
    rid, path, name = sys.argv[1], sys.argv[2], sys.argv[3]
    token = read_token()
    size = os.path.getsize(path)
    url = f"https://uploads.github.com/repos/{OWNER}/{REPO}/releases/{rid}/assets?name={name}"
    with open(path, "rb") as fh:
        data = fh.read()
    req = urllib.request.Request(
        url,
        data=data,
        method="POST",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/octet-stream",
            "Accept": "application/vnd.github+json",
            "Content-Length": str(size),
            "User-Agent": "sbp-mirror/1.0",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=1800) as r:
            j = json.load(r)
            print(f"OK {r.status} state={j.get('state')} size={j.get('size')}")
            return 0
    except urllib.error.HTTPError as e:
        print(f"ERR {e.code} {e.read()[:300].decode('utf-8', 'replace')}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
