# 品質チェックの macOS アプリ (DoquizQualityCheck)

問いの作り方 (入力が本文の文字列か画像か × 端末内のモデル・PCC・外部の LLM) を、本物のモデルで同じ見本の録画に対して比べるための、画面を持たない macOS のアプリ。GitHub Actions の macOS は仮想マシンで Apple Intelligence が使えないため、本物のモデルでは余った Mac (bannzai-mbp-3。macOS 27・Xcode 27) で動かす。CI (`.github/workflows/ci.yml` の `quality-check-macos`) は偽のモデルで動かし、ビルドと報告の形だけを確かめる。CI の macOS の runner では Vision の文字認識も画像ごとに `unknownError` を投げるため (2026-12-01 に実測)、CI の報告は足したページが 0 になる。本文の抽出の中身は bannzai-mbp-3 での実行で確かめる。

## 何をするか

`DoquizTests/SampleReadingRecordings/` の見本の録画 (横書き・縦書き) のそれぞれを、iOS のアプリと同じ部品 (`runSampleReadingPipeline`: 録画から画面を取り出し、Vision で本文を抽出してページを足し、問いを作る) で動かし、組み合わせごとに次を報告に書く。

- 抽出した本文と、正解の本文との一致の度合い
- ページにせずに除いた画面の、理由ごとの数と、除いた画面ごとの理由と本文 (`Doquiz/Reading/CapturedScreenExclusion.swift` の `CapturedScreenExclusionReason`)。本の本文のページが誤って除かれていないかを見るため
- 作った問い (`--question-kinds` で選んだ種類。既定は 4 種類) と、根拠の引用が正解の本文に含まれるか
- モデルが返した問いの数 (検査を通った問いと捨てた問いの合計)、検査 (`Doquiz/Quiz/QuestionAcceptance.swift` の `questionRejectionReason`) で捨てた問いと捨てた理由、モデルが問いを返せなかった時の失敗の説明。問いが 0 問の時に、モデルが返さなかったのか、検査で落ちたのかを見分けるため
- 本文の抽出と問いの作成にかかった秒数
- 使えなかった組み合わせは、飛ばした理由 (`skipped`)。問いを作れなかった組み合わせは、失敗の説明 (`failed`)

報告は `--output` のディレクトリ (既定は `tmp/quality-check`) の `report.json` (前の回と比べる値) と `report.txt` (人が読む表) に、組み合わせが 1 つ終わるたびに書き直す。

## iOS のアプリと共有している部品

`Doquiz/` のうち、画面に依らないファイルだけを `DoquizQualityCheck` のターゲットにも入れている。入れるファイルの一覧は `Doquiz.xcodeproj/project.pbxproj` の `Exceptions for "Doquiz" folder in "DoquizQualityCheck" target` (`membershipExceptions`) が正。共有するファイルが UIKit・SwiftUI を使う型に依るようになったら、macOS のビルド (CI の `quality-check-macos`) が落ちる。

## bannzai-mbp-3 で本物のモデルで動かす

作業用の Mac から `remote-mac` で、push 済みのブランチを向こうに渡して動かす (`remote-mac --help`。2 台の役割は castle の `~/.claude/documents/rules/two-macs-by-tailscale-hostname.md`)。

```sh
remote-mac check bannzai/doquiz
remote-mac run bannzai/doquiz <ブランチか commit> -- '
  set -e
  mkdir -p tmp
  xcodebuild -project Doquiz.xcodeproj -target DoquizQualityCheck -configuration Debug SYMROOT="$PWD/tmp/build" build > tmp/quality-check-build.log
  tmp/build/Debug/DoquizQualityCheck.app/Contents/MacOS/DoquizQualityCheck --models onDevice,privateCloudCompute --commit "$(git rev-parse HEAD)"
'
```

- `run` の最後の出力が `report.txt` の中身。ファイルは `remote-mac sync bannzai/doquiz <ブランチか commit>` が出す向こうの worktree の `tmp/quality-check/` にあり、`scp bannzai-mbp-3:<worktree>/tmp/quality-check/report.json tmp/` で手元に取り出せる
- 端末内のモデルは、向こうの Apple Intelligence が有効な時だけ使える。使えない時は `skipped` (「端末内のモデルが使えない」) になる
- PCC (`privateCloudCompute`) は、2026-12-01 に bannzai-mbp-3 で動かした時、4 つの組み合わせのどれも `failed` (`FoundationModels.LanguageModelError Code=-1`) になった。開発用の署名 (ad hoc) で `com.apple.developer.private-cloud-compute` の entitlement を持たないことが原因かは未確認。PCC は全部の録画のほかのモデルの後に動かす (PCC で落ちても、それより前の組み合わせの報告を全部の録画で残すため)
- 外部の LLM (OpenAI・Gemini) の API キーは、アプリが環境変数 `OPENAI_API_KEY`・`GEMINI_API_KEY` から読む (値は報告にも出力にも書かない)。キーを bannzai-mbp-3 に渡す決まりはまだ無いため、上のコマンドでは外部の LLM の組み合わせは `skipped` (「API キーが保存されていない」) になる
- 録画 2 本 × 入力 2 通り × モデルの数だけ組み合わせがあり、端末内のモデル 1 つで数分かかる
- 見本の録画の本文は短く、組み合わせごとに問いが 1 問 (選んだ種類の先頭) しか作られない。四択以外の種類を確かめる時は `--question-kinds summaryTrueFalse` のように 1 種類に絞って動かす

## 偽のモデルで動かす (CI と同じ)

```sh
DoquizQualityCheck --fake-model --output tmp/quality-check
```

偽のモデル (`PageQuotingQuizEngine`) はページごとに本文の最初の行を引用した記述の問いを 1 問作る。本文の抽出は本物 (Vision) を使う。本文の抽出に失敗した画像は、失敗の説明を標準エラーに 1 行ずつ書く。

## 引数

引数の一覧と既定の値は `Doquiz/DeveloperMenu/QualityCheckOptions.swift` の `qualityCheckOptions` の document コメントが正。
