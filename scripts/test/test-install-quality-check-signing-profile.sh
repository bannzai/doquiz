#!/usr/bin/env bash
# scripts/install-quality-check-signing-profile.sh が、App Store Connect の profile の状態 (無い・ACTIVE・INVALID・期限切れ) に応じて
# 作る・そのまま使う・消して作り直すを選び、PCC の entitlement がある profile だけを向こうの Mac に置くことと、
# 証明書か端末が違う profile を作り直すことと、API の呼び出しが失敗した時と App ID が無い時は exit 1 で止まり何も置かないことと、
# 名前の一部だけが同じ profile に触れないことを確かめる。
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
# 環境変数 FAKE_PROFILE_STATE (none・ACTIVE・INVALID) の状態と FAKE_PROFILE_EXPIRATION (既定は先の日付) の期限で、
# FAKE_PROFILE_CERTIFICATE・FAKE_PROFILE_DEVICE (既定はスクリプトの certificate_id・device_id) の証明書と端末を含む profile を、POST /v1/profiles には新しい profile を返す。
# profile の中身は、本物の profile と同じく FAKE_PROFILE_ENTITLEMENT の鍵と FAKE_PROFILE_ENTITLEMENT_VALUE (既定は <true/>) の値を改行とタブを挟んで並べた文字列。METHOD と PATH が FAKE_FAIL_CALL で始まる呼び出しは、exit 3 で失敗する
# (asc-api.sh が API の失敗で返す exit code が 1 とは限らないため、1 でない値にする)。
# FAKE_SIMILAR_PROFILE_STATE がある時は、名前の一部だけが同じ profile (Doquiz.QualityCheck.MacDevelopment.Local) をその状態で先頭に足す
# (本物の API の filter[name] が名前の一部の一致でも返すため)。
# FAKE_BUNDLE_IDS が no-exact の時は、GET /v1/bundleIds に似た名前の App ID (app.bannzai.doquiz.qualitycheck) だけを返す。
cat > "$work_directory/fake-asc-api.sh" <<'FAKE'
#!/usr/bin/env bash
echo "$1 $2" >> "$FAKE_DIRECTORY/calls.log"
if [ -n "${FAKE_FAIL_CALL:-}" ] && [[ "$1 $2" == "$FAKE_FAIL_CALL"* ]]; then
  echo "API の失敗: $1 $2" >&2
  exit 3
fi
content="$(printf '<key>%s</key>\n\t\t%s' "$FAKE_PROFILE_ENTITLEMENT" "${FAKE_PROFILE_ENTITLEMENT_VALUE:-<true/>}" | base64 | tr -d '\n')"
case "$1 $2" in
  "GET /v1/profiles?"*)
    if [ "$FAKE_PROFILE_STATE" = "none" ]; then
      echo '{"data": []}'
    else
      printf '{"data": [{"id": "OLD", "attributes": {"name": "Doquiz.QualityCheck.MacDevelopment", "profileState": "%s", "expirationDate": "%s", "uuid": "old-uuid", "profileContent": "%s"}, "relationships": {"certificates": {"data": [{"type": "certificates", "id": "%s"}]}, "devices": {"data": [{"type": "devices", "id": "%s"}]}}}]}\n' "$FAKE_PROFILE_STATE" "${FAKE_PROFILE_EXPIRATION:-2999-01-01T00:00:00.000+00:00}" "$content" "${FAKE_PROFILE_CERTIFICATE:-ALDDFQ9DPN}" "${FAKE_PROFILE_DEVICE:-4AASQD7TT7}"
    fi | if [ -n "${FAKE_SIMILAR_PROFILE_STATE:-}" ]; then
      jq -c --arg state "$FAKE_SIMILAR_PROFILE_STATE" --arg content "$content" '.data = [{id: "SIMILAR", attributes: {name: "Doquiz.QualityCheck.MacDevelopment.Local", profileState: $state, expirationDate: "2999-01-01T00:00:00.000+00:00", uuid: "similar-uuid", profileContent: $content}}] + .data'
    else
      cat
    fi
    ;;
  "GET /v1/bundleIds?"*)
    if [ "${FAKE_BUNDLE_IDS:-}" = "no-exact" ]; then
      echo '{"data": [{"id": "OTHER", "attributes": {"identifier": "app.bannzai.doquiz.qualitycheck"}}]}'
    else
      echo '{"data": [{"id": "BUNDLE", "attributes": {"identifier": "app.bannzai.doquiz"}}, {"id": "OTHER", "attributes": {"identifier": "app.bannzai.doquiz.qualitycheck"}}]}'
    fi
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
assert_equal "置いた profile は API が返した中身" "$(cat "$work_directory/none/remote/Doquiz.QualityCheck.MacDevelopment.provisionprofile")" "$(printf '<key>com.apple.developer.private-cloud-compute</key>\n\t\t<true/>')"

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

# PCC の entitlement の鍵があっても値が true でない profile は、使えないため置かないことを確かめる
FAKE_PROFILE_ENTITLEMENT_VALUE="<false/>" run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/pcc-false"
assert_equal "PCC の entitlement が false の profile では exit 1" "$?" "1"
assert_equal "PCC の entitlement が false の profile は置かない" "$([ -e "$work_directory/pcc-false/remote" ] && echo exists || echo missing)" "missing"
assert_equal "PCC の entitlement が false の時は理由を書く" "$(grep -c 'com.apple.developer.private-cloud-compute が true ではありません' "$work_directory/pcc-false/output.log")" "1"

FAKE_PROFILE_EXPIRATION="2000-01-01T00:00:00.000+00:00" run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/expired"
assert_equal "期限を過ぎた ACTIVE の profile がある時は exit 0" "$?" "0"
assert_equal "期限を過ぎた ACTIVE の profile は消して作り直す" "$(grep -E '^(POST|DELETE) ' "$work_directory/expired/calls.log" | tr '\n' ',')" "DELETE /v1/profiles/OLD,POST /v1/profiles,"

# ACTIVE で期限が先でも、スクリプトが指す証明書か端末を含まない profile は消して作り直すことを確かめる (含む時は上の ACTIVE のケースでそのまま使う)
FAKE_PROFILE_CERTIFICATE="OLDCERT" run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/other-certificate"
assert_equal "前の証明書の ACTIVE の profile がある時は exit 0" "$?" "0"
assert_equal "前の証明書の ACTIVE の profile は消して作り直す" "$(grep -E '^(POST|DELETE) ' "$work_directory/other-certificate/calls.log" | tr '\n' ',')" "DELETE /v1/profiles/OLD,POST /v1/profiles,"
FAKE_PROFILE_DEVICE="OLDDEVICE" run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/other-device"
assert_equal "別の端末の ACTIVE の profile がある時は exit 0" "$?" "0"
assert_equal "別の端末の ACTIVE の profile は消して作り直す" "$(grep -E '^(POST|DELETE) ' "$work_directory/other-device/calls.log" | tr '\n' ',')" "DELETE /v1/profiles/OLD,POST /v1/profiles,"
assert_equal "作り直す profile は今の証明書と端末を指す" "$(jq -r '[.data.relationships.certificates.data[0].id, .data.relationships.devices.data[0].id] | join(",")' "$work_directory/other-device/request.json")" "ALDDFQ9DPN,4AASQD7TT7"

# API の呼び出しが失敗した時は、呼び出しごとに exit 1 で止まり、profile を置かないことを確かめる (状態は、その呼び出しまで進む状態にする)
for case in "none|GET /v1/profiles?|profiles-get" "none|GET /v1/bundleIds?|bundle-get" "none|POST /v1/profiles|post" "INVALID|DELETE /v1/profiles/|delete"; do
  IFS='|' read -r state call name <<< "$case"
  FAKE_FAIL_CALL="$call" run_script "$state" com.apple.developer.private-cloud-compute "$work_directory/fail-$name"
  assert_equal "API の $call が失敗した時は exit 1" "$?" "1"
  assert_equal "API の $call が失敗した時は profile を置かない" "$([ -e "$work_directory/fail-$name/remote" ] && echo exists || echo missing)" "missing"
done
assert_equal "GET /v1/bundleIds が失敗した時は profile を作らない" "$(grep -c '^POST ' "$work_directory/fail-bundle-get/calls.log")" "0"

FAKE_BUNDLE_IDS=no-exact run_script none com.apple.developer.private-cloud-compute "$work_directory/no-bundle"
assert_equal "app.bannzai.doquiz の App ID が無く似た名前だけある時は exit 1" "$?" "1"
assert_equal "app.bannzai.doquiz の App ID が無い時は似た名前の App ID で profile を作らない" "$(grep -c '^POST ' "$work_directory/no-bundle/calls.log")" "0"
assert_equal "app.bannzai.doquiz の App ID が無い時は理由を書く" "$(grep -c 'App ID (app.bannzai.doquiz) が App Store Connect にありません' "$work_directory/no-bundle/output.log")" "1"

# 名前の一部だけが同じ profile は、先頭に返っても使わず、INVALID でも消さないことを確かめる
FAKE_SIMILAR_PROFILE_STATE=ACTIVE run_script ACTIVE com.apple.developer.private-cloud-compute "$work_directory/similar-active"
assert_equal "名前の一部だけが同じ ACTIVE の profile が先にある時は exit 0" "$?" "0"
assert_equal "名前の一部だけが同じ profile ではなく、名前が同じ profile を置く" "$(grep -c "UUID old-uuid" "$work_directory/similar-active/output.log"),$(grep -c -E '^(POST|DELETE) ' "$work_directory/similar-active/calls.log")" "1,0"
FAKE_SIMILAR_PROFILE_STATE=INVALID run_script none com.apple.developer.private-cloud-compute "$work_directory/similar-invalid"
assert_equal "名前の一部だけが同じ INVALID の profile しか無い時は exit 0" "$?" "0"
assert_equal "名前の一部だけが同じ INVALID の profile は消さずに、名前が同じ profile を作る" "$(grep -E '^(POST|DELETE) ' "$work_directory/similar-invalid/calls.log" | tr '\n' ',')" "POST /v1/profiles,"

echo "PASS: $pass / FAIL: $fail"
[ "$fail" -eq 0 ]
