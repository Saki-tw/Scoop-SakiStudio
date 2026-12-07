#!/usr/bin/env bash
# 驗證 bucket/ 下的 Scoop 安裝清單：
#   1. 是合法 JSON
#   2. 必要欄位存在且非空：version、description、homepage、license
#   3. 每個下載網址都有對應的 SHA-256 雜湊（64 個十六進位字元）
#   4. 每個下載網址都下載得到（HTTP 200）
# 任何一項不符即以結束碼 1 結束。需要 jq 與 curl。
set -euo pipefail

fail=0
report() {
  echo "::error file=$1::$2"
  fail=1
}

shopt -s nullglob
manifests=(bucket/*.json)
if [ ${#manifests[@]} -eq 0 ]; then
  echo "::error::bucket/ 下沒有任何清單"
  exit 1
fi

for f in "${manifests[@]}"; do
  echo "檢查 $f"

  if ! jq -e . "$f" >/dev/null 2>&1; then
    report "$f" "不是合法的 JSON"
    continue
  fi

  for key in version description homepage license; do
    if ! jq -e --arg k "$key" '(.[$k] // "") | tostring | length > 0' "$f" >/dev/null; then
      report "$f" "缺少必要欄位 ${key}"
    fi
  done

  # 每列一組「網址<TAB>雜湊」，同時支援頂層與 architecture 區塊的寫法
  pairs=$(jq -r '
    [ {url, hash} ] + [ (.architecture // {})[] | {url, hash} ]
    | map(select(.url != null))
    | .[] | [ (.url | tostring), ((.hash // "") | tostring) ] | @tsv' "$f")

  if [ -z "$pairs" ]; then
    report "$f" "找不到下載網址 (url)"
    continue
  fi

  while IFS=$'\t' read -r url hash; do
    if ! [[ "${hash#sha256:}" =~ ^[0-9a-fA-F]{64}$ ]]; then
      report "$f" "雜湊不是 64 碼的 SHA-256：\"${hash}\"（網址 ${url}）"
    fi
    code=$(curl -s -o /dev/null -I -L --max-time 30 -w '%{http_code}' "$url" || true)
    if [ "$code" != "200" ]; then
      report "$f" "下載網址回應 HTTP ${code}：${url}"
    fi
  done <<<"$pairs"
done

if [ "$fail" -ne 0 ]; then
  echo "驗證失敗"
  exit 1
fi
echo "全部清單通過"
