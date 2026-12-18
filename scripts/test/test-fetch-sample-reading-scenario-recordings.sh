#!/usr/bin/env bash
# scripts/fetch-sample-reading-scenario-recordings.sh が、manifest の録画を取り出してハッシュを確かめて置き、
# 取り出せない・ハッシュが違う・manifest の形が違う時は置かずに exit 1 で終わることを確かめる。
# 取得元は file:// の偽の Release で、ネットワークを使わない。
# Usage: bash scripts/test/test-fetch-sample-reading-scenario-recordings.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../fetch-sample-reading-scenario-recordings.sh"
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

# `path` の中身の SHA-256 を出力する。
file_sha256() {
  if command -v sha256sum > /dev/null; then
    sha256sum "$1" | awk '{print $1}'
  else
    shasum -a 256 "$1" | awk '{print $1}'
  fi
}

# 偽の Release: <work>/release/<タグ>/<ファイル名>
mkdir -p "$work_directory/release/tag-1"
printf 'recording-a' > "$work_directory/release/tag-1/a.mp4"
printf 'recording-b' > "$work_directory/release/tag-1/b.mp4"
sha_a=$(file_sha256 "$work_directory/release/tag-1/a.mp4")
sha_b=$(file_sha256 "$work_directory/release/tag-1/b.mp4")
export SAMPLE_READING_RECORDINGS_BASE_URL="file://$work_directory/release"

# manifest (第 1 引数のパス) に、第 2 引数の JSON を書く。
write_manifest() {
  printf '%s' "$2" > "$1"
}

# 正しい manifest では、全部の録画を置いて exit 0
write_manifest "$work_directory/ok.json" "{\"recordings\":[{\"name\":\"a.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_a\"},{\"name\":\"b.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_b\"}]}"
bash "$script" "$work_directory/ok.json" "$work_directory/out-ok" > "$work_directory/ok.log" 2>&1
assert_equal "正しい manifest では exit 0" "$?" "0"
assert_equal "1 本目の中身を置く" "$(cat "$work_directory/out-ok/a.mp4")" "recording-a"
assert_equal "2 本目の中身を置く" "$(cat "$work_directory/out-ok/b.mp4")" "recording-b"

# 2 回目は取り出さずに exit 0 (何回実行しても同じ結果)
rm "$work_directory/release/tag-1/a.mp4"
bash "$script" "$work_directory/ok.json" "$work_directory/out-ok" > "$work_directory/ok2.log" 2>&1
assert_equal "同じハッシュのファイルが既にあれば、取得元が無くても exit 0" "$?" "0"
assert_equal "既にあるファイルは取り出さない" "$(grep -c "既にある" "$work_directory/ok2.log")" "2"
printf 'recording-a' > "$work_directory/release/tag-1/a.mp4"

# 置いてあるファイルの中身が違えば、取り出し直す
printf 'broken' > "$work_directory/out-ok/b.mp4"
bash "$script" "$work_directory/ok.json" "$work_directory/out-ok" > "$work_directory/ok3.log" 2>&1
assert_equal "置いてあるファイルの中身が違う時は取り出し直して exit 0" "$?" "0"
assert_equal "取り出し直した中身" "$(cat "$work_directory/out-ok/b.mp4")" "recording-b"

# ハッシュが違う録画は置かずに exit 1 (ほかの録画は置く)
write_manifest "$work_directory/wrong-hash.json" "{\"recordings\":[{\"name\":\"a.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_b\"},{\"name\":\"b.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_b\"}]}"
bash "$script" "$work_directory/wrong-hash.json" "$work_directory/out-wrong" > "$work_directory/wrong.log" 2>&1
assert_equal "ハッシュが違う録画があれば exit 1" "$?" "1"
assert_equal "ハッシュが違う録画は置かない" "$(test -e "$work_directory/out-wrong/a.mp4" && echo exists || echo missing)" "missing"
assert_equal "ハッシュが違う録画の途中のファイルを残さない" "$(test -e "$work_directory/out-wrong/a.mp4.download" && echo exists || echo missing)" "missing"
assert_equal "ほかの録画は置く" "$(cat "$work_directory/out-wrong/b.mp4")" "recording-b"

# 取得元に無い録画は exit 1
write_manifest "$work_directory/missing.json" "{\"recordings\":[{\"name\":\"c.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/missing.json" "$work_directory/out-missing" > "$work_directory/missing.log" 2>&1
assert_equal "取得元に無い録画があれば exit 1" "$?" "1"
assert_equal "取得元に無い録画は置かない" "$(test -e "$work_directory/out-missing/c.mp4" && echo exists || echo missing)" "missing"

# ファイル名にパスの区切りがある行は取り出さずに exit 1 (manifest で別の場所を指させない)
write_manifest "$work_directory/path.json" "{\"recordings\":[{\"name\":\"../a.mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/path.json" "$work_directory/out-path/inner" > "$work_directory/path.log" 2>&1
assert_equal "ファイル名にパスの区切りがあれば exit 1" "$?" "1"
assert_equal "ファイル名にパスの区切りがある行は置かない" "$(test -e "$work_directory/out-path/a.mp4" && echo exists || echo missing)" "missing"

# タグにパスの区切りがある行と、ハッシュが 64 桁の 16 進でない行も取り出さずに exit 1 (ファイル名が正しくても通さない)
write_manifest "$work_directory/tag.json" "{\"recordings\":[{\"name\":\"a.mp4\",\"tag\":\"../tag-1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/tag.json" "$work_directory/out-tag" > /dev/null 2>&1
assert_equal "タグにパスの区切りがあれば exit 1" "$?" "1"
assert_equal "タグにパスの区切りがある行は置かない" "$(test -e "$work_directory/out-tag/a.mp4" && echo exists || echo missing)" "missing"
write_manifest "$work_directory/sha.json" '{"recordings":[{"name":"a.mp4","tag":"tag-1","sha256":"ABC"}]}'
bash "$script" "$work_directory/sha.json" "$work_directory/out-sha" > /dev/null 2>&1
assert_equal "ハッシュの形が違えば exit 1" "$?" "1"
assert_equal "ハッシュの形が違う行は置かない" "$(test -e "$work_directory/out-sha/a.mp4" && echo exists || echo missing)" "missing"

# ファイル名が「..」の行は取り出さずに exit 1 (置き場所の 1 つ上を指させない)。「..」を含むが別の名前 (a..mp4) は取り出す
mkdir -p "$work_directory/release/tag-1"
printf 'recording-a' > "$work_directory/release/tag-1/a..mp4"
write_manifest "$work_directory/dotdot.json" "{\"recordings\":[{\"name\":\"..\",\"tag\":\"tag-1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/dotdot.json" "$work_directory/out-dotdot/inner" > /dev/null 2>&1
assert_equal "ファイル名が .. なら exit 1" "$?" "1"
assert_equal "ファイル名が .. の行は置き場所の 1 つ上に何も置かない" "$(ls -A "$work_directory/out-dotdot" | grep -vx inner | wc -l | tr -d ' ')" "0"
write_manifest "$work_directory/dotname.json" "{\"recordings\":[{\"name\":\"a..mp4\",\"tag\":\"tag-1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/dotname.json" "$work_directory/out-dotname" > /dev/null 2>&1
assert_equal "名前に .. を含むが別の名前なら exit 0" "$?" "0"
assert_equal "名前に .. を含む別の名前は置く" "$(cat "$work_directory/out-dotname/a..mp4")" "recording-a"

# ファイル名が「.」の行と、タグが「..」「.」の行も、取り出しを試みずに形の違いとして exit 1。
# タグが「..」「.」の時の URL (<前の部分>/../a.mp4・<前の部分>/./a.mp4) が指す場所に、ハッシュの合う録画を置いておく
# (判定が無ければ取り出せてしまい exit 0 になるため、判定が止めていることを確かめられる)
printf 'recording-a' > "$work_directory/a.mp4"
printf 'recording-a' > "$work_directory/release/a.mp4"
for case_name in name-dot tag-dotdot tag-dot; do
  case "$case_name" in
    name-dot) name="." tag="tag-1" ;;
    tag-dotdot) name="a.mp4" tag=".." ;;
    tag-dot) name="a.mp4" tag="." ;;
  esac
  write_manifest "$work_directory/$case_name.json" "{\"recordings\":[{\"name\":\"$name\",\"tag\":\"$tag\",\"sha256\":\"$sha_a\"}]}"
  bash "$script" "$work_directory/$case_name.json" "$work_directory/out-$case_name/inner" > "$work_directory/$case_name.log" 2>&1
  assert_equal "name=$name tag=$tag なら exit 1" "$?" "1"
  assert_equal "name=$name tag=$tag は形の違いとして止める" "$(grep -c "manifest の行の形が違う" "$work_directory/$case_name.log")" "1"
  assert_equal "name=$name tag=$tag の行は何も置かない" "$(find "$work_directory/out-$case_name" -mindepth 1 -not -path "$work_directory/out-$case_name/inner" | wc -l | tr -d ' ')" "0"
done
# タグに「..」を含むが別のタグ (v..1) は取り出す
mkdir -p "$work_directory/release/v..1"
printf 'recording-a' > "$work_directory/release/v..1/a.mp4"
write_manifest "$work_directory/dottag.json" "{\"recordings\":[{\"name\":\"a.mp4\",\"tag\":\"v..1\",\"sha256\":\"$sha_a\"}]}"
bash "$script" "$work_directory/dottag.json" "$work_directory/out-dottag" > /dev/null 2>&1
assert_equal "タグに .. を含むが別のタグなら exit 0" "$?" "0"
assert_equal "タグに .. を含む別のタグの録画は置く" "$(cat "$work_directory/out-dottag/a.mp4")" "recording-a"

# 録画が 1 つも無い manifest と、読めない manifest は exit 1
write_manifest "$work_directory/empty.json" '{"recordings":[]}'
bash "$script" "$work_directory/empty.json" "$work_directory/out-empty" > /dev/null 2>&1
assert_equal "録画が 1 つも無い manifest は exit 1" "$?" "1"
write_manifest "$work_directory/broken.json" 'not json'
bash "$script" "$work_directory/broken.json" "$work_directory/out-broken" > /dev/null 2>&1
assert_equal "読めない manifest は exit 1" "$?" "1"
bash "$script" "$work_directory/no-such.json" "$work_directory/out-none" > /dev/null 2>&1
assert_equal "manifest が無い時は exit 1" "$?" "1"

echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
