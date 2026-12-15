#!/usr/bin/env bash
# scripts/write-secrets-xcconfig.sh が、環境変数 REVENUECAT_PUBLIC_API_KEY_IOS と CLAUDE_APP_ATTEST_CLIENT_ID の値を xcconfig の 1 行ずつとして書き出し、
# xcconfig を壊す値では書き出さずに止まることを確かめる。値はテスト用の偽物だけを使う。
# Usage: bash scripts/test/test-write-secrets-xcconfig.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../write-secrets-xcconfig.sh"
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

# REVENUECAT_PUBLIC_API_KEY_IOS の値 (第 1 引数。"unset" なら未設定) と、未設定の CLAUDE_APP_ATTEST_CLIENT_ID でスクリプトを実行し、
# 出力先 (第 2 引数) に書く。標準出力と標準エラーは出力先に .log を付けたファイルに残し、exit code を返す。
run_script() {
  local value="$1" output_path="$2"
  if [ "$value" = "unset" ]; then
    env -u REVENUECAT_PUBLIC_API_KEY_IOS -u CLAUDE_APP_ATTEST_CLIENT_ID bash "$script" "$output_path" > "$output_path.log" 2>&1
  else
    env -u CLAUDE_APP_ATTEST_CLIENT_ID REVENUECAT_PUBLIC_API_KEY_IOS="$value" bash "$script" "$output_path" > "$output_path.log" 2>&1
  fi
}

# CLAUDE_APP_ATTEST_CLIENT_ID の値 (第 1 引数) と、空の REVENUECAT_PUBLIC_API_KEY_IOS でスクリプトを実行し、出力先 (第 2 引数) に書く。
# 標準出力と標準エラーは出力先に .log を付けたファイルに残し、exit code を返す。
run_script_with_client_id() {
  local value="$1" output_path="$2"
  REVENUECAT_PUBLIC_API_KEY_IOS= CLAUDE_APP_ATTEST_CLIENT_ID="$value" bash "$script" "$output_path" > "$output_path.log" 2>&1
}

run_script "appl_FakeKey123" "$work_directory/key.xcconfig"
assert_equal "値がある時は exit 0" "$?" "0"
assert_equal "値がある時は、その値を 1 行目に書き出す" "$(cat "$work_directory/key.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = appl_FakeKey123\nCLAUDE_APP_ATTEST_CLIENT_ID = ')"
assert_equal "値を標準出力と標準エラーに出さない" "$(grep -c "appl_FakeKey123" "$work_directory/key.xcconfig.log")" "0"

run_script "appl_FakeKey123" "$work_directory/key.xcconfig"
assert_equal "2 回実行しても同じ内容のまま" "$(cat "$work_directory/key.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = appl_FakeKey123\nCLAUDE_APP_ATTEST_CLIENT_ID = ')"

run_script "" "$work_directory/key.xcconfig"
assert_equal "値が空の時は exit 0" "$?" "0"
assert_equal "値が空の時は、前の値を残さず空の値を書き出す" "$(cat "$work_directory/key.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = \nCLAUDE_APP_ATTEST_CLIENT_ID = ')"

run_script "unset" "$work_directory/unset.xcconfig"
assert_equal "環境変数が未設定の時は exit 0" "$?" "0"
assert_equal "環境変数が未設定の時は、空の値を書き出す" "$(cat "$work_directory/unset.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = \nCLAUDE_APP_ATTEST_CLIENT_ID = ')"

# xcconfig を壊す値 (止まる側) と、形が近いが壊さない値 (通る側) を並べる。
run_script "appl_Fake//Key" "$work_directory/slash.xcconfig"
assert_equal "// を含む値 (xcconfig のコメントになる) は exit 1" "$?" "1"
assert_equal "// を含む値では出力先を作らない" "$([ -e "$work_directory/slash.xcconfig" ] && echo exists || echo missing)" "missing"
assert_equal "止まった時も値を標準出力と標準エラーに出さない" "$(grep -c "appl_Fake" "$work_directory/slash.xcconfig.log")" "0"

run_script "appl_Fake Key" "$work_directory/space.xcconfig"
assert_equal "空白を含む値は exit 1" "$?" "1"

run_script "$(printf 'appl_Fake\nOTHER_SETTING = 1')" "$work_directory/newline.xcconfig"
assert_equal "改行を含む値 (別の設定を足せる) は exit 1" "$?" "1"
assert_equal "改行を含む値では出力先を作らない" "$([ -e "$work_directory/newline.xcconfig" ] && echo exists || echo missing)" "missing"

run_script "appl_Fake_Key_9" "$work_directory/underscore.xcconfig"
assert_equal "_ と数字を含む値は exit 0" "$?" "0"
assert_equal "_ と数字を含む値は、そのまま書き出す" "$(cat "$work_directory/underscore.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = appl_Fake_Key_9\nCLAUDE_APP_ATTEST_CLIENT_ID = ')"

run_script 'appl_$(OTHER_SETTING)' "$work_directory/expansion.xcconfig"
assert_equal '$(…) を含む値 (xcconfig がほかの設定の値に置き換える) は exit 1' "$?" "1"
assert_equal '$(…) を含む値では出力先を作らない' "$([ -e "$work_directory/expansion.xcconfig" ] && echo exists || echo missing)" "missing"

run_script "appl_Fake=Key" "$work_directory/equal.xcconfig"
assert_equal "= を含む値は exit 1" "$?" "1"

run_script 'appl_"Fake"' "$work_directory/quote.xcconfig"
assert_equal '" を含む値は exit 1' "$?" "1"

# 出力先を省いた時は、スクリプトの 1 つ上のディレクトリの Secrets.xcconfig に書く。
# リポジトリの直下の Secrets.xcconfig に触れないよう、スクリプトを一時ディレクトリの scripts/ に写して実行する。
mkdir -p "$work_directory/repository/scripts"
cp "$script" "$work_directory/repository/scripts/write-secrets-xcconfig.sh"
env -u CLAUDE_APP_ATTEST_CLIENT_ID REVENUECAT_PUBLIC_API_KEY_IOS="appl_DefaultPath" bash "$work_directory/repository/scripts/write-secrets-xcconfig.sh" > "$work_directory/default-path.log" 2>&1
assert_equal "出力先を省いた時は exit 0" "$?" "0"
assert_equal "出力先を省いた時は、スクリプトの 1 つ上のディレクトリの Secrets.xcconfig に書く" "$(cat "$work_directory/repository/Secrets.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = appl_DefaultPath\nCLAUDE_APP_ATTEST_CLIENT_ID = ')"
assert_equal "出力先を省いた時は、scripts/ の中に書かない" "$([ -e "$work_directory/repository/scripts/Secrets.xcconfig" ] && echo exists || echo missing)" "missing"

run_script_with_client_id "clnt_FakeClient123" "$work_directory/client.xcconfig"
assert_equal "client ID がある時は exit 0" "$?" "0"
assert_equal "client ID がある時は、その値を 2 行目に書き出す" "$(cat "$work_directory/client.xcconfig")" "$(printf 'REVENUECAT_PUBLIC_API_KEY_IOS = \nCLAUDE_APP_ATTEST_CLIENT_ID = clnt_FakeClient123')"
assert_equal "client ID を標準出力と標準エラーに出さない" "$(grep -c "clnt_FakeClient123" "$work_directory/client.xcconfig.log")" "0"

# client ID でも、xcconfig を壊す値 (止まる側) と、形が近いが壊さない値 (通る側) を並べる。
run_script_with_client_id "clnt_Fake//Client" "$work_directory/client-slash.xcconfig"
assert_equal "// を含む client ID は exit 1" "$?" "1"
assert_equal "// を含む client ID では出力先を作らない" "$([ -e "$work_directory/client-slash.xcconfig" ] && echo exists || echo missing)" "missing"
assert_equal "止まった時も client ID を標準出力と標準エラーに出さない" "$(grep -c "clnt_Fake" "$work_directory/client-slash.xcconfig.log")" "0"
run_script_with_client_id "clnt_Fake_Client_9" "$work_directory/client-underscore.xcconfig"
assert_equal "_ と数字を含む client ID は exit 0" "$?" "0"

# 出力先の権限は 600 にする。新しく作る時 (止まる側: 既定の umask では 644 になる) と、前から 644 のファイルがある時の両方を確かめる。
run_script_with_client_id "clnt_FakeClient123" "$work_directory/mode-new.xcconfig"
assert_equal "新しく作る出力先の権限は 600" "$(ls -l "$work_directory/mode-new.xcconfig" | cut -c1-10)" "-rw-------"
: > "$work_directory/mode-existing.xcconfig"; chmod 644 "$work_directory/mode-existing.xcconfig"
run_script_with_client_id "clnt_FakeClient123" "$work_directory/mode-existing.xcconfig"
assert_equal "前から 644 の出力先も 600 にする" "$(ls -l "$work_directory/mode-existing.xcconfig" | cut -c1-10)" "-rw-------"
# 通常のファイルでない出力先 (/dev/null) は権限を変えずに通る (止まる側に入れない)
REVENUECAT_PUBLIC_API_KEY_IOS= CLAUDE_APP_ATTEST_CLIENT_ID="clnt_FakeClient123" bash "$script" /dev/null > "$work_directory/dev-null.log" 2>&1
assert_equal "/dev/null への書き出しは exit 0" "$?" "0"

echo "passed: $pass, failed: $fail"
[ "$fail" -eq 0 ]
