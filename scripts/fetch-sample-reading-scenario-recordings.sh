#!/usr/bin/env bash
# 読書アプリを模倣した見た目の台本の録画を、GitHub の Release の添付ファイルから取り出し、中身のハッシュを確かめて置く。
#
# 録画はリポジトリに入れず (owner の決定: https://github.com/bannzai/doquiz/issues/166#issuecomment-7450524815 )、
# 取得元 (Release のタグとファイル名) と中身の SHA-256 だけを録画の一覧 (下の manifest) に置く。
# 録画を正解と比べるテスト (DoquizTests/SampleReadingScenarioRecordingTests.swift) は、ビルドの前にこのスクリプトで録画を置いてから動かす。
#
# Usage: bash scripts/fetch-sample-reading-scenario-recordings.sh [<manifest>] [<置き場所>]
#   manifest の既定: DoquizTests/SampleReadingRecordings/sample-reading-scenario-recordings.json
#   置き場所の既定: manifest と同じディレクトリ
# 環境変数 SAMPLE_READING_RECORDINGS_BASE_URL: 取得元の URL の前の部分 (既定: https://github.com/bannzai/doquiz/releases/download)。
#   URL は <前の部分>/<タグ>/<ファイル名>。テストが file:// を渡すために置く
#
# manifest の形: {"recordings": [{"name": "<ファイル名>", "tag": "<Release のタグ>", "sha256": "<中身の SHA-256>"}, ...]}
# 置き場所に同じハッシュのファイルが既にあれば取り出さない (何回実行しても同じ結果になる)。
# 取り出した中身のハッシュが manifest と違う時は、そのファイルを置かずに残さない。
#
# exit code: 0 = 全部の録画を置いた / 1 = 取り出せない・ハッシュが違う・manifest を読めない録画がある (全部を試してから 1 で終わる)
set -u

manifest="${1:-DoquizTests/SampleReadingRecordings/sample-reading-scenario-recordings.json}"
destination="${2:-$(dirname "$manifest")}"
# 公開リポジトリの Release の添付ファイルは、認証なしで取り出せる URL を持つ
base_url="${SAMPLE_READING_RECORDINGS_BASE_URL:-https://github.com/bannzai/doquiz/releases/download}"

# `path` の中身の SHA-256 を小文字の 16 進で出力する (macOS は shasum、Linux は sha256sum)。
file_sha256() {
  local path="$1"
  if command -v sha256sum > /dev/null; then
    sha256sum "$path" | awk '{print $1}'
  else
    shasum -a 256 "$path" | awk '{print $1}'
  fi
}

if ! entries=$(jq -er '.recordings[] | [.name, .tag, .sha256] | @tsv' "$manifest" 2> /dev/null) || [ -z "$entries" ]; then
  echo "manifest を読めない、または録画が 1 つも無い: $manifest" >&2
  exit 1
fi
mkdir -p "$destination"

failed=0
while IFS=$'\t' read -r name tag sha256; do
  # ファイル名とタグは URL とパスに入れるため、英数字と ._- だけにし、「.」と「..」を通さない (manifest を書き換えて別の場所を指させないため)
  if [[ ! "$name" =~ ^[A-Za-z0-9._-]+$ || ! "$tag" =~ ^[A-Za-z0-9._-]+$ || ! "$sha256" =~ ^[0-9a-f]{64}$ ]] \
    || [[ "$name" == "." || "$name" == ".." || "$tag" == "." || "$tag" == ".." ]]; then
    echo "manifest の行の形が違う: name=$name tag=$tag" >&2
    failed=1
    continue
  fi
  target="$destination/$name"
  if [ -f "$target" ] && [ "$(file_sha256 "$target")" = "$sha256" ]; then
    echo "既にある: $name"
    continue
  fi
  download="$target.download"
  # 3 回は、Release の添付ファイルの一時的な取得の失敗を吸収するための回数
  if ! curl -fsSL --retry 3 -o "$download" "$base_url/$tag/$name"; then
    echo "取り出せない: $base_url/$tag/$name" >&2
    rm -f "$download"
    failed=1
    continue
  fi
  actual=$(file_sha256 "$download")
  if [ "$actual" != "$sha256" ]; then
    echo "ハッシュが違う: $name (manifest: $sha256 / 取り出した中身: $actual)" >&2
    rm -f "$download"
    failed=1
    continue
  fi
  if ! mv "$download" "$target"; then
    echo "置けない: $target" >&2
    rm -f "$download"
    failed=1
    continue
  fi
  echo "取り出した: $name"
done <<< "$entries"

exit "$failed"
