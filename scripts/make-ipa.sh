#!/usr/bin/env bash
# 把编译好的 .app 装进 Payload/ 打成 .ipa（未签名）
# 用法：bash scripts/make-ipa.sh <MGControl.app 路径> <输出目录>
set -euo pipefail

APP="${1:?需要 .app 路径}"
OUT="${2:-out}"
NAME="MGControl-unsigned.ipa"

test -d "$APP" || { echo "找不到 $APP"; exit 1; }

rm -rf "$OUT/payload-tmp"
mkdir -p "$OUT/payload-tmp/Payload"
cp -R "$APP" "$OUT/payload-tmp/Payload/"

# 未签名包清掉残留签名，避免装的时候冲突
if command -v codesign >/dev/null 2>&1; then
  codesign --remove-signature "$OUT/payload-tmp/Payload/$(basename "$APP")" || true
fi

( cd "$OUT/payload-tmp" && zip -qry "../$NAME" Payload )
rm -rf "$OUT/payload-tmp"

echo "==> $(cd "$OUT" && pwd)/$NAME"
ls -lh "$OUT/$NAME"
