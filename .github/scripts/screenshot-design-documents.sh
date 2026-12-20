#!/usr/bin/env bash
# documents/design の資料 (<資料>/index.html) を、引数で渡した画面の大きさごとにブラウザで開いて全体の画像を撮る。
# 使い方: screenshot-design-documents.sh <資料の配信元の URL> <画像の出力先のディレクトリ> <名前の末尾>=<幅>,<高さ>...
#   例: screenshot-design-documents.sh http://localhost:8001 screenshots mobile=390,844 desktop=1360,900
#   画像は <出力先>/design-<資料のディレクトリ名>-<名前の末尾>.png に置く。
# 前提: 環境変数 PLAYWRIGHT_VERSION (使う playwright の版)。資料の配信と playwright のブラウザの用意は呼び出し側が行う。
# 何回実行しても同じ結果になる (ページを読むだけで、画像は同じ名前で上書きする)。
set -euo pipefail

base_url="$1"
output_directory="$2"
shift 2

# 資料の中の動きで一番長いもの (quiz-look-2026-11-25 の案 C の判定の点滅。0.5 秒×3 回を 1 秒遅れで始める) が
# 2.5 秒で終わるため、終わった後の状態を撮れるように 0.5 秒の余裕を足した
settle_milliseconds=3000

mkdir -p "$output_directory"
for directory in documents/design/*/; do
  name="$(basename "$directory")"
  for size in "$@"; do
    npx --yes "playwright@${PLAYWRIGHT_VERSION}" screenshot --full-page --viewport-size="${size#*=}" --wait-for-timeout="$settle_milliseconds" \
      "${base_url}/${name}/index.html" "${output_directory}/design-${name}-${size%%=*}.png"
  done
done
