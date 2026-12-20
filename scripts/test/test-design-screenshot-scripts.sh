#!/usr/bin/env bash
# .github/scripts の documents/design の資料を撮るスクリプトが、画面の大きさの指定どおりに playwright を呼び、
# 前提の環境変数が無い・形が違う時は撮らずに止まることを確かめる。playwright は偽物に替え、ブラウザは起動しない。
# Usage: bash scripts/test/test-design-screenshot-scripts.sh (リポジトリの直下で実行する)
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

repository="$(cd "$(dirname "$0")/../.." && pwd)"
screenshot_script="$repository/.github/scripts/screenshot-design-documents.sh"
motion_script="$repository/.github/scripts/check-design-motion.cjs"
work_directory="$(mktemp -d)"

pass=0
fail=0

# 結果 (第 2 引数) が期待 (第 3 引数) と一致することを確かめる。
assert_equal() {
  local description="$1" actual="$2" expected="$3"
  if [ "$actual" = "$expected" ]; then
    echo "PASS: $description"
    pass=$((pass + 1))
  else
    echo "FAIL: $description (期待: '$expected' / 実際: '$actual')"
    fail=$((fail + 1))
  fi
}

# 受け取った引数を 1 行にして記録する偽の npx。NPX_FAIL_FIRST=1 の時は最初の呼び出しだけ失敗する (撮影の失敗の代わり)。
# 最後の呼び出しは成功させ、スクリプトの終了コードが最後の npx のものになる退行 (set -e を外す等) でもテストが落ちるようにする。
mkdir -p "$work_directory/bin"
cat > "$work_directory/bin/npx" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$NPX_CALLS"
! { [ "${NPX_FAIL_FIRST:-0}" = "1" ] && [ "$(wc -l < "$NPX_CALLS")" -eq 1 ]; }
EOF
chmod +x "$work_directory/bin/npx"

# 偽の npx で撮影のスクリプトを実行する。第 1 引数は呼び出しを記録するファイル、残りは画面の大きさの指定。
run_screenshot() {
  local calls="$1"
  shift
  : > "$calls"
  (cd "$repository" && PATH="$work_directory/bin:$PATH" NPX_CALLS="$calls" PLAYWRIGHT_VERSION=9.9.9 \
    bash "$screenshot_script" http://localhost:8001 "$work_directory/shots" "$@" > "$calls.log" 2>&1)
}

documents=()
for directory in "$repository"/documents/design/*/; do
  documents+=("$(basename "$directory")")
done
first="${documents[0]}"

run_screenshot "$work_directory/two.txt" mobile=390,844 desktop=1360,900
assert_equal "大きさを 2 つ渡すと exit 0" "$?" "0"
assert_equal "資料の数 × 大きさの数だけ playwright を呼ぶ" "$(wc -l < "$work_directory/two.txt" | tr -d ' ')" "$((${#documents[@]} * 2))"
assert_equal "スマートフォンの幅は = の後ろの大きさで、名前の末尾は = の前" \
  "$(grep -c -- "--viewport-size=390,844 --wait-for-timeout=3000 http://localhost:8001/${first}/index.html $work_directory/shots/design-${first}-mobile.png" "$work_directory/two.txt")" "1"
assert_equal "PC の幅も同じ形で撮る" \
  "$(grep -c -- "--viewport-size=1360,900 --wait-for-timeout=3000 http://localhost:8001/${first}/index.html $work_directory/shots/design-${first}-desktop.png" "$work_directory/two.txt")" "1"
assert_equal "playwright は PLAYWRIGHT_VERSION の版を使う" "$(grep -vc "^--yes playwright@9.9.9 screenshot --full-page " "$work_directory/two.txt")" "0"
assert_equal "画像の出力先のディレクトリを作る" "$([ -d "$work_directory/shots" ] && echo yes)" "yes"

run_screenshot "$work_directory/one.txt" desktop-macos=1360,900
assert_equal "大きさを 1 つ渡すと exit 0" "$?" "0"
assert_equal "大きさが 1 つなら資料の数だけ呼ぶ" "$(wc -l < "$work_directory/one.txt" | tr -d ' ')" "${#documents[@]}"
assert_equal "名前の末尾に - を含む指定もそのまま使う" "$(grep -c -- "design-${first}-desktop-macos.png" "$work_directory/one.txt")" "1"

: > "$work_directory/no-version.txt"
(cd "$repository" && env -u PLAYWRIGHT_VERSION PATH="$work_directory/bin:$PATH" NPX_CALLS="$work_directory/no-version.txt" \
  bash "$screenshot_script" http://localhost:8001 "$work_directory/shots" mobile=390,844 > /dev/null 2>&1)
assert_equal "PLAYWRIGHT_VERSION が無いと exit 0 以外で止まる" "$([ "$?" -ne 0 ] && echo stopped)" "stopped"
assert_equal "PLAYWRIGHT_VERSION が無いと playwright を呼ばない" "$(wc -l < "$work_directory/no-version.txt" | tr -d ' ')" "0"

# 最初の撮影 (npx) が失敗したら、残りの資料と大きさを撮らずに exit 0 以外で止まる。
# 止まらないと、画像が欠けたまま workflow の step が成功する。
: > "$work_directory/failing.txt"
(cd "$repository" && PATH="$work_directory/bin:$PATH" NPX_CALLS="$work_directory/failing.txt" NPX_FAIL_FIRST=1 PLAYWRIGHT_VERSION=9.9.9 \
  bash "$screenshot_script" http://localhost:8001 "$work_directory/shots" mobile=390,844 desktop=1360,900 > /dev/null 2>&1)
assert_equal "最初の撮影が失敗すると exit 0 以外で止まる" "$([ "$?" -ne 0 ] && echo stopped)" "stopped"
assert_equal "最初の撮影が失敗すると後の撮影を呼ばない" "$(wc -l < "$work_directory/failing.txt" | tr -d ' ')" "1"

# 動きの確認のスクリプトが require する playwright を偽物にする。ブラウザを起動しようとしたら印を出して止まる。
mkdir -p "$work_directory/node_modules/playwright"
cat > "$work_directory/node_modules/playwright/index.js" <<'EOF'
module.exports = { chromium: { launch: async () => { console.log('LAUNCHED'); process.exit(0); } } };
EOF

# 第 1 引数を DESIGN_DESKTOP_VIEWPORT_SIZE (unset なら未設定) にして動きの確認のスクリプトを実行し、出力を返す。
run_motion() {
  if [ "$1" = "unset" ]; then
    env -u DESIGN_DESKTOP_VIEWPORT_SIZE NODE_PATH="$work_directory/node_modules" node "$motion_script" http://localhost/ "$work_directory" prefix 2>&1
  else
    DESIGN_DESKTOP_VIEWPORT_SIZE="$1" NODE_PATH="$work_directory/node_modules" node "$motion_script" http://localhost/ "$work_directory" prefix 2>&1
  fi
}

assert_equal "<幅>,<高さ> の形ならブラウザの起動まで進む" "$(run_motion 1360,900)" "LAUNCHED"
# 高さだけが不正 (unset・1360・1360,abc・空文字・1360,0・1360,)、幅だけが不正 (abc,900・0,900・-1,900・1.5,900・,900)、
# 値が 3 つ (1360,900,123)。
for value in unset 1360 1360,abc "" 1360,0 1360, abc,900 0,900 -1,900 1.5,900 ,900 1360,900,123; do
  output="$(run_motion "$value")"
  status=$?
  assert_equal "DESIGN_DESKTOP_VIEWPORT_SIZE が '$value' だと exit 1" "$status" "1"
  assert_equal "DESIGN_DESKTOP_VIEWPORT_SIZE が '$value' だとブラウザを起動しない" "$(echo "$output" | grep -c LAUNCHED)" "0"
done

echo "PASS: $pass / FAIL: $fail"
[ "$fail" -eq 0 ]
