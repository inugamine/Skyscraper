#!/bin/bash
#
# sync-reader-js.sh
#
# リーダーモードの本文の抜き出し (Preprocess.js) を、Mezzanine から Skyscraper へ写す。
# 抜き出しは Mezzanine が本家で、Skyscraper は一字も変えずに同じ物を使う (ReaderMode.swift)。
# Mezzanine の Shared/Preprocess.js を直したら、これを走らせてから Skyscraper をビルドする。
#
# Mezzanine の置き場所が違うときは MEZZANINE=/path/to/Mezzanine ./sync-reader-js.sh
#

set -euo pipefail

MEZZANINE="${MEZZANINE:-$HOME/Development/Mezzanine/Mezzanine}"
SRC="${MEZZANINE}/Shared/Preprocess.js"
DST="$(cd "$(dirname "$0")" && pwd)/Skyscraper/Preprocess.js"

if [ ! -f "${SRC}" ]; then
    echo "Mezzanine の Preprocess.js が見つからない: ${SRC}" >&2
    exit 1
fi

if cmp -s "${SRC}" "${DST}"; then
    echo "同じ中身なので、何もしなかった。"
    exit 0
fi

cp "${SRC}" "${DST}"
echo "写した: ${SRC} → ${DST}"
