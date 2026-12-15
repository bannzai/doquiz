#!/usr/bin/env bash
# scripts/install-quality-check-signing-profile.sh が、App Store Connect の profile の状態 (無い・ACTIVE・INVALID) に応じて
# 作る・そのまま使う・消して作り直すを選び、PCC の entitlement がある profile だけを向こうの Mac に置くことを確かめる。
# App Store Connect の API と ssh・scp は偽物に差し替え、本物の API と Mac には触れない。
# Usage: bash scripts/test/test-install-quality-check-signing-profile.sh
# exit code: 0 = 全件 PASS / 1 = 失敗あり
set -u

script="$(cd "$(dirname "$0")" && pwd)/../install-quality-check-signing-profile.sh"
work_directory="$(mktemp -d)"
trap 'rm -rf "$work_directory"' EXIT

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

# 偽の App Store Connect の API。呼ばれた METHOD と PATH を calls.log に足し、GET /v1/profiles には
# 環境変数 FAKE_PROFILE_STATE (none・ACTIVE・INVALID) の状態と FAKE_PROFILE_EXPIRATION (既定は先の日付) の期限の profile を、POST /v1/profiles には新しい profile を返す。
# profile の中身は FAKE_PROFILE_ENTITLEMENT の鍵を含む文字列。
cat > "$work_directory/fake-asc-api.sh" <<'FAKE'
#!/usr/bin/env bash
echo "$1 $2" >> "$FAKE_DIRECTORY/calls.log"
content="$(printf '<key>%s</key><true/>' "$FAKE_PROFILE_ENTITLEMENT" | base64 | tr -d '\n')"
case "$1 $2" in
  "GET /v1/profiles?"*)
    if [ "$FAKE_PROFILE_STATE" = "none" ]; then
      echo '{"data": []}'
    else
      printf '{"data": [{"id": "OLD", "attributes": {"profileState": "%s", "expirationDate": "%s", "uuid": "old-uuid", "profileContent": "%s"}}]}\n' "$FAKE_PROFILE_STATE" "${FAKE_PROFILE_EXPIRATION:-2999-01-01T00:00:00.000+00:00}" "$content"
    fi
    ;;
  "GET /v1/bundleIds?"*)
    echo '{"data": [{"id": "BUNDLE", "attributes": {"identifier": "app.bannzai.doquiz"}}, {"id": "OTHER", "attributes": {"identifier": "app.bannzai.doquiz.qualitycheck"}}]}'
    ;;
  "POST /v1/profiles")
    cp "${3#@}" "$FAKE_DIRECTORY/request.json"
    printf '{"data": {"id": "NEW", "attributes": {"profileState": "ACTIVE", "uuid": "new-uuid", "profileContent": "%s"}}}\n' "$content"
    ;;
  "DELETE /v1/profiles/"*)
    ;;
  *)
    echo "想定外の呼び出し: $*" >&2
    exit 1
    ;;
esac
FAKE

# 偽の ssh と scp。scp は送ったファイルを送り先の名前で remote/ に写し、ssh は何もしない。
mkdir -p "$work_directory/bin"
cat > "$work_directory/bin/ssh" <<'FAKE'
#!/usr/bin/env bash
echo "ssh $*" >> "$FAKE_DIRECTORY/calls.log"
FAKE
cat > "$work_directory/bin/scp" <<'FAKE'
#!/usr/bin/env bash
mkdir -p "$FAKE_DIRECTORY/remote"
cp "$2" "$FAKE_DIRECTORY/remote/$(basename "${3#*:}")"
FAKE
chmod +x "$work_directory/bin/ssh" "$work_directory/bin/scp"

# 状態 (第 1 引数) と profile の中の entitlement (第 2 引数) でスクリプトを実行し、exit code を返す。
# 呼び出しの記録と送ったファイルは、状態ごとのディレクトリ (第 3 引数) に残す。
run_script() {
  local state="$1" entitlement="$2" directory="$3"
  mkdir -p "$directory"
  FAKE_DIRECTORY="$directory" FAKE_PROFILE_STATE="$state" FAKE_PROFILE_ENTITLEMENT="$entitlement" \
    ASC_API_SCRIPT="$work_directory/fake-asc-api.sh" PATH="$work_directory/bin:$PATH" \
    bash "$script" > "$directory/output.log" 2>&1
}

run_script none com.apple.developer.private-cloud-compute "$work_directory/none"
assert_equal "profile が無い時は exit 0" "$?" "0"
assert_equal "profile が無い時は作る" "$(grep -c '^POST /v1/profiles$' "$work_directory/none/calls.log")" "1"
assert_equal "作る profile は Mac の開発用" "$(jq -r '.data.attributes.profileType' "$work_directory/none/request.json")" "MAC_APP_DEVELOPMENT"
assert_equal "作る profile は app.bannzai.doquiz の App ID を指す" "$(jq -r '.data.relationships.bundleId.data.id' "$work_directory/none/request.json")" "BUNDLE"
assert_equal "作った profile を profile の名前で置く" "$(ls "$work_directory/none/remote")" "Doquiz.QualityCheck.MacDevelopment.provisionprofile"
assert_equal "置いた profile は API が返した中身" "$(cat "$work_directory/none/remote/Doquiz.QualityCheck.MacDevelopment.provisionprofile")" "<key>com.apple.developer.private-cloud-compute</key><true/>"

run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/active"
assert_equal "ACTIVE の profile がある時は exit 0" "$?" "0"
assert_equal "ACTIVE の profile がある時は作らない" "$(grep -c -E '^(POST|DELETE) ' "$work_directory/active/calls.log")" "0"
assert_equal "ACTIVE の profile をそのまま置く" "$(grep -c "^GET /v1/profiles?filter\[name\]=Doquiz.QualityCheck.MacDevelopment&" "$work_directory/active/calls.log"),$(ls "$work_directory/active/remote")" "1,Doquiz.QualityCheck.MacDevelopment.provisionprofile"

run_script INVALID com.apple.developer.private-cloud-compute "$work_directory/invalid"
assert_equal "INVALID の profile がある時は exit 0" "$?" "0"
assert_equal "INVALID の profile は消す" "$(grep -c '^DELETE /v1/profiles/OLD$' "$work_directory/invalid/calls.log")" "1"
assert_equal "INVALID の profile は消した後に作り直す" "$(grep -E '^(POST|DELETE) ' "$work_directory/invalid/calls.log" | tr '\n' ',')" "DELETE /v1/profiles/OLD,POST /v1/profiles,"
assert_equal "作り直した profile を置く" "$(ls "$work_directory/invalid/remote")" "Doquiz.QualityCheck.MacDevelopment.provisionprofile"
assert_equal "作り直した profile の UUID を出力に書く" "$(grep -c "UUID new-uuid" "$work_directory/invalid/output.log")" "1"

run_script ACTIVE com.apple.developer.devicecheck.appattest-environment "$work_directory/no-pcc"
assert_equal "PCC の entitlement が無い profile では exit 1" "$?" "1"
assert_equal "PCC の entitlement が無い profile は置かない" "$([ -e "$work_directory/no-pcc/remote" ] && echo exists || echo missing)" "missing"

FAKE_PROFILE_EXPIRATION="2000-01-01T00:00:00.000+00:00" run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/expired"
assert_equal "期限を過ぎた ACTIVE の profile がある時は exit 0" "$?" "0"
assert_equal "期限を過ぎた ACTIVE の profile は消して作り直す" "$(grep -E '^(POST|DELETE) ' "$work_directory/expired/calls.log" | tr '\n' ',')" "DELETE /v1/profiles/OLD,POST /v1/profiles,"

echo "PASS: $pass / FAIL: $fail"
[ "$fail" -eq 0 ]
