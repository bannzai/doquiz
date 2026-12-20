#!/usr/bin/env bash
# 品質チェックの macOS アプリ (DoquizQualityCheck) を QUALITY_CHECK_SIGNING=Development で署名するための
# Mac の開発用の provisioning profile (Doquiz.QualityCheck.MacDevelopment) を App Store Connect の API で用意し、bannzai-mbp-3 に置く。
#
# - 名前が同じ profile (名前の一部だけが同じ profile は別のものとして触れない) が ACTIVE で期限 (expirationDate) が先で、
#   下の certificate_id の証明書と device_id の端末を含むならそれを取り出す。INVALID (App ID の capability を変えると INVALID になる) か、
#   期限を過ぎているか、証明書か端末が違えば消して作り直す。無ければ作る
# - 取り出した profile で PCC の entitlement が true でない時 (鍵が無いか、値が false) は置かずに止まる (App ID の capability が外れている)
# - 置き場所は向こうの ~/Library/Developer/Xcode/UserData/Provisioning Profiles/Doquiz.QualityCheck.MacDevelopment.provisionprofile。
#   xcodebuild は中の名前で探し、ファイル名は問わない (2026-12-15 に bannzai-mbp-3 で、この名前のファイルだけを置いて署名できた)。
#   UUID ではなく profile の名前をファイル名にするのは、作り直した時に前の profile を上書きし、同じ名前の profile を 2 つ残さないため
#
# Usage: bash scripts/install-quality-check-signing-profile.sh
# 環境変数:
#   ASC_API_KEY_ID / ASC_API_KEY_ISSUER_ID / ASC_API_KEY_P8_BASE64 (必須。ASC_API_SCRIPT が読む)
#   ASC_API_SCRIPT   App Store Connect の API を呼ぶスクリプト (既定は ios-deploy-actions skill の asc-api.sh。テストで差し替える)
#   REMOTE_MAC_HOST  profile を置く Mac の ssh の Host (既定 bannzai-mbp-3)
# exit code: 0 = 置いた / 1 = API の失敗か、App ID (app.bannzai.doquiz) が無いか、profile で PCC の entitlement が true でない / 2 = 必要なコマンドが無い
set -euo pipefail

profile_name="Doquiz.QualityCheck.MacDevelopment"
bundle_identifier="app.bannzai.doquiz"
# bannzai-mbp-3 のキーチェーンに秘密鍵がある Apple Development の証明書 (期限 2027-07-11。2026-12-15 に指紋で照合した)。
# 証明書を替えた時は、向こうの `security find-identity -v -p codesigning` の指紋と App Store Connect の証明書の指紋を照らして書き換える
certificate_id="ALDDFQ9DPN"
# bannzai-mbp-3 を Mac の端末として App Store Connect に登録した id
device_id="4AASQD7TT7"
required_entitlement="com.apple.developer.private-cloud-compute"

remote_host="${REMOTE_MAC_HOST:-bannzai-mbp-3}"

for command in jq base64 ssh scp; do
  command -v "$command" > /dev/null || { echo "$command がありません" >&2; exit 2; }
done

# App Store Connect の API を呼ぶ (引数は asc-api.sh と同じ METHOD PATH [BODY])。応答の body を標準出力に出し、失敗の時は exit 1 で止まる
# (コマンド置換の中で呼んだ時は、置換が 1 を返し、set -e でスクリプトも exit 1 で止まる)
asc() { bash "${ASC_API_SCRIPT:-$HOME/.claude/skills/ios-deploy-actions/scripts/asc-api.sh}" "$@" || exit 1; }

work_directory="$(mktemp -d)"
trap 'rm -rf "$work_directory"' EXIT

# filter[name] は名前の一部が一致する profile も返す (2026-12-15 に、Doquiz.QualityCheck.MacDevelopment で
# Doquiz.QualityCheck.MacDevelopment.Local が返った) ため、名前が同じものだけを残す
existing="$(asc GET "/v1/profiles?filter[name]=$profile_name&fields[profiles]=name,profileState,profileContent,uuid,expirationDate,certificates,devices&include=certificates,devices&fields[certificates]=serialNumber&fields[devices]=name&limit[certificates]=50&limit[devices]=50" | jq --arg name "$profile_name" '[.data[] | select(.attributes.name == $name)]')"
profile_json=""
if [ "$(jq 'length' <<< "$existing")" -gt 0 ]; then
  state="$(jq -r '.[0].attributes.profileState' <<< "$existing")"
  expiration_date="$(jq -r '.[0].attributes.expirationDate' <<< "$existing")"
  signing="$(jq -r --arg certificate "$certificate_id" --arg device "$device_id" \
    '.[0].relationships | if ((.certificates.data // []) | any(.id == $certificate)) and ((.devices.data // []) | any(.id == $device)) then "current" else "other" end' <<< "$existing")"
  # 期限は ISO 8601 の UTC (例 2027-12-15T07:04:10.000+00:00)。先頭の日時の部分を文字列で比べる
  if [ "$state" = "ACTIVE" ] && [[ "${expiration_date:0:19}" > "$(date -u +%Y-%m-%dT%H:%M:%S)" ]] && [ "$signing" = "current" ]; then
    echo "既にある profile を使う (state=$state, 期限 $expiration_date)"
    profile_json="$(jq '.[0]' <<< "$existing")"
  else
    echo "使えない profile を消して作り直す (state=$state, 期限 $expiration_date, 証明書と端末 $signing)"
    asc DELETE "/v1/profiles/$(jq -r '.[0].id' <<< "$existing")" > /dev/null
  fi
fi

if [ -z "$profile_json" ]; then
  bundle_id="$(asc GET "/v1/bundleIds?filter[identifier]=$bundle_identifier" | jq -r --arg identifier "$bundle_identifier" '[.data[] | select(.attributes.identifier == $identifier)][0].id // empty')"
  [ -n "$bundle_id" ] || { echo "App ID ($bundle_identifier) が App Store Connect にありません" >&2; exit 1; }
  jq -n --arg name "$profile_name" \
    --arg bundle "$bundle_id" \
    --arg certificate "$certificate_id" --arg device "$device_id" \
    '{data: {type: "profiles", attributes: {name: $name, profileType: "MAC_APP_DEVELOPMENT"},
      relationships: {bundleId: {data: {type: "bundleIds", id: $bundle}},
        certificates: {data: [{type: "certificates", id: $certificate}]},
        devices: {data: [{type: "devices", id: $device}]}}}}' > "$work_directory/request.json"
  profile_json="$(asc POST /v1/profiles "@$work_directory/request.json" | jq '.data')"
  echo "profile を作った"
fi

profile_path="$work_directory/$profile_name.provisionprofile"
jq -r '.attributes.profileContent' <<< "$profile_json" | base64 -d > "$profile_path"

# profile は署名した plist (CMS) で、entitlement の鍵と値は平文のまま中に入っている。鍵と値の間には改行とタブがある
# (2026-12-19 に Doquiz.QualityCheck.MacDevelopment.Local で、鍵の次の行が <true/> だった) ため、空白を除いてから鍵と値の並びを探す
# grep -q は見つけた時点で読むのをやめ、tr が SIGPIPE で止まると pipefail で見つけたのに見つからない扱いになるため、出力を捨てて最後まで読む
if ! LC_ALL=C tr -d ' \t\r\n' < "$profile_path" | grep -a -F "<key>$required_entitlement</key><true/>" > /dev/null; then
  echo "profile で $required_entitlement が true ではありません (鍵が無いか、値が false)。App ID ($bundle_identifier) の PCC の capability を確かめてください" >&2
  exit 1
fi

remote_directory="Library/Developer/Xcode/UserData/Provisioning Profiles"
ssh "$remote_host" "mkdir -p '$remote_directory'"
scp -q "$profile_path" "$remote_host:$remote_directory/$profile_name.provisionprofile"
echo "置いた: $remote_host:~/$remote_directory/$profile_name.provisionprofile (UUID $(jq -r '.attributes.uuid' <<< "$profile_json"))"
