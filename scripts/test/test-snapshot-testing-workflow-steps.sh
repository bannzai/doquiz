#!/usr/bin/env bash
# .github/workflows/snapshot-testing.yml の「Record baselines」の step の shell 本体を workflow からそのまま切り出し、
# xcodebuild を偽物に差し替えて、基準画像が全部書き直された時だけ成功することを確かめる
# (撮れなかった時に、リポジトリにある古い基準画像を撮り直した画像として上げないため)。
# Usage: bash scripts/test/test-snapshot-testing-workflow-steps.sh [<snapshot-testing.yml のパス>]
#   パスを省くと、このリポジトリの .github/workflows/snapshot-testing.yml を使う (壊した写しに当てて落ちることを確かめる時に渡す)
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

workflow="${1:-$(cd "$(dirname "$0")/../.." && pwd)/.github/workflows/snapshot-testing.yml}"
work_directory="$(mktemp -d)"
failure_count=0

# 名前が step_name の step の `run: |` の本体を、GitHub Actions の run: の既定のシェル (bash -e) に合わせて先頭に set -e を置いて
# output_path に書き出す。本体は次の step (`      - `) の手前までとする。
extract_step() {
  local step_name="$1" output_path="$2"
  {
    echo 'set -e'
    sed -n "/- name: ${step_name}\$/,/^      - /p" "$workflow" \
      | sed -n '/^        run: |$/,$p' | sed '1d' | sed '/^      - /,$d' | sed 's/^          //'
  } > "$output_path"
}

fragment="$work_directory/record-baselines.sh"
extract_step "Record baselines" "$fragment"

# 偽の xcodebuild。FAKE_XCODEBUILD_RECORDS に並べた名前の PNG だけを基準画像のディレクトリに書き直し、
# FAKE_XCODEBUILD_EXIT_CODE で終わる (撮り直したテストは実物でも失敗で終わる)。
mkdir -p "$work_directory/bin"
cat > "$work_directory/bin/xcodebuild" <<'FAKE'
#!/usr/bin/env bash
for name in $FAKE_XCODEBUILD_RECORDS; do
  printf 'recorded' > "$SNAPSHOT_BASELINE_DIR/$name.png"
done
exit "$FAKE_XCODEBUILD_EXIT_CODE"
FAKE
chmod +x "$work_directory/bin/xcodebuild"

# case_name の場合を、existing_baselines の PNG を置いた基準画像のディレクトリで実行し、exit code と標準エラーを
# expected_exit_code・expected_message (空なら確かめない) と比べる。
run_case() {
  local case_name="$1" existing_baselines="$2" records="$3" xcodebuild_exit_code="$4" expected_exit_code="$5" expected_message="$6"
  local case_directory="$work_directory/$case_name"
  mkdir -p "$case_directory/runner-temp" "$case_directory/baselines"
  for name in $existing_baselines; do
    printf 'old' > "$case_directory/baselines/$name.png"
    # 撮り直しの前に置かれた画像にするため、更新時刻を過去にする
    touch -t 202001010000 "$case_directory/baselines/$name.png"
  done
  local actual_exit_code=0
  (
    cd "$case_directory" || exit 1
    PATH="$work_directory/bin:$PATH" \
      RUNNER_TEMP="$case_directory/runner-temp" \
      SNAPSHOT_BASELINE_DIR="$case_directory/baselines" \
      FAKE_XCODEBUILD_RECORDS="$records" \
      FAKE_XCODEBUILD_EXIT_CODE="$xcodebuild_exit_code" \
      bash "$fragment"
  ) > /dev/null 2> "$case_directory/stderr" || actual_exit_code=$?
  if [ "$actual_exit_code" != "$expected_exit_code" ]; then
    echo "FAIL: $case_name: exit $actual_exit_code (期待 $expected_exit_code)。stderr: $(cat "$case_directory/stderr")"
    failure_count=$((failure_count + 1))
    return
  fi
  if [ -n "$expected_message" ] && ! grep -qF "$expected_message" "$case_directory/stderr"; then
    echo "FAIL: $case_name: stderr に「$expected_message」が無い。stderr: $(cat "$case_directory/stderr")"
    failure_count=$((failure_count + 1))
    return
  fi
  echo "PASS: $case_name"
}

if ! grep -q 'xcodebuild test' "$fragment"; then
  echo "FAIL: Record baselines の step の本体を切り出せなかった ($workflow)"
  exit 1
fi

# 全部を撮り直した時は、xcodebuild が失敗で終わっても成功する (撮り直したテストは実物でも失敗で終わるため)
run_case all-recorded-with-failing-xcodebuild "testA testB" "testA testB" 65 0 ""
run_case all-recorded-with-passing-xcodebuild "testA testB" "testA testB" 0 0 ""
# 基準画像がまだ無いテストを足した時: 新しい画像だけが撮られ、古い画像は無い
run_case first-recording-without-old-baselines "" "testA" 65 0 ""
# 一部だけ撮り直せた時は、撮り直せなかった画像の名前を出して失敗する
run_case one-not-recorded "testA testB" "testA" 65 1 "testB.png"
# 1 枚も撮れなかった時 (ビルドや simulator の失敗) は、古い画像があっても失敗する
run_case none-recorded-with-old-baselines "testA testB" "" 65 1 "testA.png"
# 1 枚も撮れず、古い画像も無い時も失敗する
run_case none-recorded-without-old-baselines "" "" 65 1 "1 枚も撮れていない"

if [ "$failure_count" -gt 0 ]; then
  echo "$failure_count 件失敗"
  exit 1
fi
echo "全件 PASS"
