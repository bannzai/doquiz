#!/usr/bin/env bash
# 環境変数 REVENUECAT_PUBLIC_API_KEY_IOS と CLAUDE_APP_ATTEST_CLIENT_ID の値を、Doquiz.xcconfig が読み込む git 管理外の Secrets.xcconfig に書き出す。
#
# 使い方: bash scripts/write-secrets-xcconfig.sh [出力先のパス]
#   出力先を省くと、リポジトリの直下の Secrets.xcconfig に書く。
#
# - 環境変数が未設定か空の時は、空の値を書く (REVENUECAT_PUBLIC_API_KEY_IOS が空ならアプリは RevenueCat の SDK を初期化せず、
#   購入の画面は商品を取得できない時の表示になる。CLAUDE_APP_ATTEST_CLIENT_ID が空なら、開発者メニューで Claude を選べない)。
# - 何回実行しても、出力先は環境変数の今の値を 1 行ずつ持つ同じ内容になる (冪等)。
# - 値は標準出力・標準エラーに出さない。出力先が通常のファイルなら、権限を 600 にしてから書く。
#
# exit code:
#   0: 書き出した
#   1: どれかの値に英数字と _ 以外の文字がある (xcconfig は // 以降をコメントとして落とし、空白や改行で別の設定を足せるため、書き出さずに止める)
set -euo pipefail

output_path="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/Secrets.xcconfig}"
names=(REVENUECAT_PUBLIC_API_KEY_IOS CLAUDE_APP_ATTEST_CLIENT_ID)

for name in "${names[@]}"; do
  if [[ ! "${!name:-}" =~ ^[A-Za-z0-9_]*$ ]]; then
    echo "Error: $name に英数字と _ 以外の文字があります (値は表示しません)" >&2
    exit 1
  fi
done

# client ID は secret として扱うため、ほかの利用者が読めない権限 (600) のファイルにしてから値を書く。前から 644 のファイルがあっても 600 にする
# (/dev/null のような通常のファイルでない出力先は権限を変えない)。
if [ ! -e "$output_path" ] || [ -f "$output_path" ]; then
  (umask 077 && : >> "$output_path")
  chmod 600 "$output_path"
fi
for name in "${names[@]}"; do
  printf '%s = %s\n' "$name" "${!name:-}"
done > "$output_path"

for name in "${names[@]}"; do
  if [ -n "${!name:-}" ]; then
    echo "Secrets.xcconfig に $name を書き出しました: $output_path"
  else
    echo "$name が空のため、空の値を書き出しました: $output_path"
  fi
done
