# 品質チェックの macOS アプリ (DoquizQualityCheck)

問いの作り方 (入力が本文の文字列か画像か × 端末内のモデル・PCC・外部の LLM) を、本物のモデルで同じ見本の録画に対して比べるための、画面を持たない macOS のアプリ。GitHub Actions の macOS は仮想マシンで Apple Intelligence が使えないため、本物のモデルでは余った Mac (bannzai-mbp-3。macOS 27・Xcode 27) で動かす。CI (`.github/workflows/ci.yml` の `quality-check-macos`) は偽のモデルで動かし、ビルドと報告の形だけを確かめる。CI の macOS の runner では Vision の文字認識も画像ごとに `unknownError` を投げるため (2026-12-01 に実測)、CI の報告は足したページが 0 になる。本文の抽出の中身は bannzai-mbp-3 での実行で確かめる。

## 何をするか

`DoquizTests/SampleReadingRecordings/` の見本の録画のうち、下の「見本の本」の 6 本 (読書アプリを模倣した見た目の台本の録画 `sample-reading-scenario-*.mp4` は除く。台本の録画は `DoquizTests/SampleReadingScenarioRecordingTests.swift` が正解と比べるために使う) のそれぞれを、iOS のアプリと同じ部品 (`runSampleReadingPipeline`: 録画から画面を取り出し、Vision で本文を抽出してページを足し、問いを作る) で動かし、組み合わせごとに次を報告に書く。

- 抽出した本文と、正解の本文との一致の度合い
- ページにせずに除いた画面の、理由ごとの数と、除いた画面ごとの理由と本文 (`Doquiz/Reading/CapturedScreenExclusion.swift` の `CapturedScreenExclusionReason`)。本の本文のページが誤って除かれていないかを見るため
- 作った問い (`--question-kinds` で選んだ種類。既定は 4 種類) と、根拠の引用が正解の本文に含まれるか、本文でない画面の文にだけ含まれるか (本文でない画面から作った問いか)
- 抽出したページが本文でない画面 (表紙・目次・索引・奥付か、本文の上の表示) から作られたか
- 作った問いごとの、採点役のモデルの採点 (下の「問いの採点」)
- 問いの作り方ごとに録画をまたいで合算した、合格の基準に対する結果 (下の「合格の基準」)
- モデルが返した問いの数 (検査を通った問いと捨てた問いの合計)、検査 (`Doquiz/Quiz/QuestionAcceptance.swift` の `questionRejectionReason`) で捨てた問いと捨てた理由、モデルが問いを返せなかった時の失敗の説明。問いが 0 問の時に、モデルが返さなかったのか、検査で落ちたのかを見分けるため
- 本文の抽出と問いの作成にかかった秒数
- 使えなかった組み合わせは、飛ばした理由 (`skipped`)。問いを作れなかった組み合わせは、失敗の説明 (`failed`)
- 問いを作る指示の文の候補 (`QuestionPromptCandidate`。`--question-prompt-candidates`) ごとの結果と、問いの文が回りくどいとして検査で捨てた問いの数 (下の「指示の文の候補を比べる」)
- 答えの判定の見本 (`Doquiz/DeveloperMenu/JudgementSamples.swift` の `judgementSamples`) を、判定の指示の文の候補 (`JudgementPromptCandidate`) ごとに何回か判定した、期待どおりの回数 (下の「指示の文の候補を比べる」)

報告は `--output` のディレクトリ (既定は `tmp/quality-check`) の `report.json` (前の回と比べる値) と `report.txt` (人が読む表) に、組み合わせが 1 つ終わるたびに書き直す。

## 見本の本

見本の本の定義は `Doquiz/DeveloperMenu/SampleReadingBook.swift` (このアプリのために書いた本) と `Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift` (青空文庫の本) が正。録画の並びは `sampleReadingRecordings`。

| 本 | 種類 | 録画の向き | ルビ | 出典 |
| --- | --- | --- | --- | --- |
| 岬の灯りと霧の日誌 (`misaki`) | 小説 (このアプリのために書いた文) | 横書きと縦書き | あり | なし |
| 学問のすゝめ 初編 (`gakumon`) | 実用・啓蒙 | 横書き | あり | https://www.aozora.gr.jp/cards/000296/card47061.html |
| 科学者とあたま (`kagakusha`) | 随筆・評論 | 縦書き | あり | https://www.aozora.gr.jp/cards/000042/card2359.html |
| 私の個人主義 (`kojinshugi`) | 講演 | 横書き | なし | https://www.aozora.gr.jp/cards/000148/card772.html |
| 蜘蛛の糸 (`kumonoito`) | 小説 | 縦書き | あり | https://www.aozora.gr.jp/cards/000879/card92.html |

- 青空文庫の本は、owner が実機で読んだビジネス書に近い文 (実用・評論・講演) を小説より多くし、書き方の向きとルビの有無が偏らないように選んだ。著者はどれも没後 70 年を過ぎている (福沢諭吉 1901 年・寺田寅彦 1935 年・夏目漱石 1916 年・芥川龍之介 1927 年)
- 本文は、各作品の冒頭から 3000 文字ほどを抜き出し、1 ページ 170 文字ほどに分けた (`scripts/make-sample-reading-aozora-books.py`。言語モデルを通さず決まった規則で作る)。ページの文字数は、ルビを付けて横書きと縦書きのどちらでも iPhone 17 の本文の枠に収まる量 (`DoquizTests/SampleReadingBookTests.swift`)
- 青空文庫収録ファイルの取り扱い規準 ( https://www.aozora.gr.jp/guide/kijyunn.html 。2026-12-02 に読んだ) は、保護期間の切れた作品のファイルを自由に複製でき、作品名・著者名・底本・入力者名・校正者名などの記載を消さないよう希望している。この記載はファイルの末尾の文のまま、各本の奥付のページに全部出す。取得した URL と取得した日 (2026-12-02) も奥付と定義に書く
- 作り直す時は、各本の zip (定義の `fileURL`) を 1 つのディレクトリに取得し、`python3 scripts/make-sample-reading-aozora-books.py <ディレクトリ> > Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift` を実行する

青空文庫の本は、実際の本と読書アプリの画面に近づけるため、本文のページの前後と上に本文でない画面を出す (`sampleReadingPages`)。

- 表紙 (本の名前と著者)・目次・索引 (本文に出る語と、その語が出るページの番号)・奥付 (底本・入力者・校正者の記載と出典)
- 本文の 3 ページ目を開いた時に 2 秒だけ出す、読書アプリの操作中の画面に似た表示 (上下のバー・ページ番号・進み具合・メニュー)。ほかの会社の読書アプリの名前・ロゴ・見た目は写さない
- 本文の 6 ページ目を開いた時に 2 秒だけ出す、iOS の通知に似た表示 (カレンダーの予定の通知)

本文でない画面の正解の文は `sampleReadingNonBodyTexts` が返す。品質チェックは、問いの根拠の引用が正解の本文に無く、本文でない画面の正解の文か、本文でない画面から取り込んだページ (取り込んだ文が、本文のどのページより本文でない画面の文に近いページ) の文にある時に、本文でない画面から作られた問いとする。取り込んだページの文でも見るのは、文字認識が読み違えた奥付・目次の文を引用した問いも数えるため。通知と操作中の表示の決まった文は、どの見本の本の本文にも出ない語にしている (本文に出る語だと、問いがその表示から作られたかを根拠の引用で見分けられないため)。索引の語は本文にも出るため、索引のページから作った問いのうち引用が本文にもある問いと、引用を持たずに索引の語を数えさせる問い (2026-12-02 の実行の「本文の『極楽』という言葉が使われている箇所はいくつ」) は見分けられない。端末内のモデルの採点もこの問いを「本文と関係がある」とした。

## 材料の量

| 本 | 本文のページ | 全部のページ (表紙・目次・索引・奥付を含む) | 録画の長さ | 録画の大きさ |
| --- | --- | --- | --- | --- |
| misaki (横書き・縦書き) | 5 | 5 | 約 20 秒ずつ | 約 2MB ずつ |
| gakumon | 26 | 30 | 163 秒 | 10.5MB |
| kagakusha | 21 | 25 | 132 秒 | 9.4MB |
| kojinshugi | 26 | 30 | 174 秒 | 10.1MB |
| kumonoito | 23 | 27 | 144 秒 | 9.8MB |

本は 1 冊から 5 冊、本文のページは 5 から 106 (青空文庫の本は 96) にした (issue #147 の「1 桁多く」の目安)。録画は全部で約 44MB で、`DoquizTests/SampleReadingRecordings/` に置く (bannzai-mbp-3 が push 済みの ref を取り込んで動かすため)。録画 6 本は `.github/workflows/sample-reading-recording.yml` が作る (https://github.com/bannzai/doquiz/actions/runs/46836877870 で 1 回の xcodebuild に約 15 分)。単体テストの `SampleReadingPipelineTests` が使うのは misaki の 2 本だけで、`ci.yml` の UI テストも青空文庫の本の 4 本を動かさない (録画の workflow は、見本の画面を変えた PR でマージの前に手動起動で動かす)。品質チェックは録画 6 本 × 入力 2 通りで、端末内のモデル 1 つで約 20 分かかる (2026-12-02 に bannzai-mbp-3 で実測。1 本あたり抽出と問いの作成がそれぞれ約 45〜60 秒、採点が 1 問数秒)。

## 問いの採点

問いの検査を通った問いの 1 問ずつを、採点役のモデル (`--grader-model`。既定は OpenAI) に、根拠の引用がある全部のページとその前後 1 ページの正解の本文 (`qualityCheckGradingPassage`) と一緒に渡し、次の 4 つを true か false で付けさせる (`DoquizQualityCheck/QuestionGrading.swift`)。引用のあるページだけに絞るのは、採点役に端末内のモデルを選んだ時に文脈に収まらないため。ただし短い引用が全部のページにある時は、本文全部を渡すことになり、端末内のモデルの文脈を超えることがある。

1. 本文を読めば答えられるか
2. 問いの文と答えの形 (四択・正誤・穴埋め・記述) が合っているか
3. 模範の答えが本文に照らして正しいか
4. 本文の内容と関係があるか (本の名前・目次・索引・奥付・アプリの画面・通知についての問いは false)

本文でない画面から作られたかと、文の形で決まる答えの形 (`qualityCheckQuestionFormProblem`) は、言語モデルに聞かずに規則で決める。偽のモデル (`--fake-model`) の時は採点しない。合否に使うのは、問いを作ったモデルと別のモデルの採点だけ (下の「採点役のモデル」)。

## 採点役のモデル

issue #147 は、採点役のモデルと問いを作るモデルを同じにしない方がよいかを実測で決めるとしている。2026-12-02 に bannzai-mbp-3 で、端末内のモデルで作った問い (本文の文字列から作った 26 問) を端末内のモデルで採点し、採点できた 23 問の採点と、agent が本文と問いを読んで付けた正解 (問いとして良いか悪いか) を比べた。

- agent が良いとした 9 問のうち 8 問を、端末内のモデルは「合っていない項目がある」とした (例: 選択肢が 4 つあり模範の答えも入っている四択に「選択肢が提示されていない」)
- agent が悪いとした 14 問のうち 13 問を「合っていない項目がある」とし、空欄の無い穴埋めの問い 1 問を全部の項目で合っているとした
- 一致は 23 問中 14 問。端末内のモデルは、問いの良し悪しにかかわらずほとんどの問いを「合っていない」とするため、良い問いと悪い問いを分けられない
- 3 問は「Content contains 4098 tokens, which exceeds the maximum allowed context size of 4096.」で採点に失敗した。渡した本文は 3 ページ (約 570 文字。1 ページが 190 文字の時の測定) までで、原因は未確認

- 問いを作るモデルと別のモデルとして、Private Cloud Compute (`--grader-model privateCloudCompute`) でも採点した (2026-12-02、commit 722922b)。bannzai-mbp-3 では全部の問いが「FoundationModels.LanguageModelError error -1」(下に ModelManagerError Code=1046) で失敗し、採点できなかった

- 外部の LLM でも採点した (2026-12-02、commit 6463090。owner が bannzai-mbp-3 に API キーを用意した後)。問いは端末内のモデルが作り直したため、上と別の問いになる。agent が本文と問いを読んで付けた良し悪しとの一致は次のとおり
  - OpenAI (`--grader-model openAI`): 30 問中 29 問 (本文の文字列から作った 26 問中 25 問、ページの画像から作った 4 問中 4 問)。食い違った 1 問は、本文の要約としてほぼ正しい正誤の問いを「模範の答えが正しくない」とした
  - Gemini (`--grader-model gemini`): 29 問中 25 問 (本文の文字列から作った 25 問中 21 問、ページの画像から作った 4 問中 4 問)。食い違った 4 問は、どれも「〜か」で終わる正誤の問いを「形が合う」としたもので、規則の検査 (`qualityCheckQuestionFormProblem`) が拾う
  - 外部の LLM はどちらも、奥付・表紙から作った問いを「本文と関係が無い」とした

このため、問いを作るモデルと同じモデルの採点は合否に使わず、別のモデルの採点だけを使う。採点役の既定は、一致が最も多かった OpenAI にした (`QualityCheckOptions.graderModel`)。

## 合格の基準

問いの作り方 (入力 × モデル) ごとに、録画をまたいで合算して判定する (`Doquiz/DeveloperMenu/QualityCheckCriteria.swift` の `qualityCheckCriteriaResults`)。1 回の読書の問いは本文 800 文字ごとに 1 問 (`Doquiz/Quiz/QuestionPlan.swift`) で録画 1 本では 4〜10 問になり、録画ごとでは 1 問の違いで結果が動くため。どれか 1 つでも満たさない時は不合格。

| 基準 | 値 | 根拠 |
| --- | --- | --- |
| 問いが 0 問の録画 | 0 本 | 読書を終えたのにクイズが出ない状態を見つけるため |
| 本文でない画面から作られた問い | 0 問 | owner が実機で見た「本と関係の無い問い」を見つけるため |
| 問いの文が答えの形と合わない問い (`qualityCheckQuestionFormProblem`) | 0 問 | owner が実機で見た「問いと答えの選び方が合わない問い」のうち、文の形だけで決まるもの (正誤の問いの文が疑問文か答えを書くよう頼む文・穴埋めの問いの文の空欄が 1 つでない・穴埋めでない問いの文に空欄がある・四択と記述の問いの文が問いの形でない。見分け方はアプリが問いを捨てる検査と同じ関数) |
| 採点に失敗した問い | 0 問 | 採点の失敗で、中身を見ないまま合格にしないため |
| 問いを作ったモデルと同じモデルでしか採点していない問い | 0 問 | 別のモデルの採点を見ないまま合格にしないため (採点役の既定の OpenAI で OpenAI の問いを採点した時は、`--grader-model gemini` のように別のモデルを選ぶ) |
| 問いを作ったモデルと別のモデルの採点で、4 つの項目のどれかが合っていない問いの割合 | 0.2 以下 | 外部の LLM の採点のぶれ (上の「採点役のモデル」の食い違い) を 5 問に 1 問まで許す |

規則で決まる 3 つは、許す数を置かない。次の値は報告に出すが、合否に使わない。

- 根拠の引用が正解の本文にある問いの数: 取り込んだ本文の文字認識の読み違いでも減り、問いの作り方の良し悪しと分けられないため。2026-12-02 の 2 回の実行では、どちらも本文の文字列から作った 26 問中 18 問
- 問いを作ったモデルと同じモデルの採点: 上の「採点役のモデル」の理由

合否は報告 (`report.txt` の「合格の基準に対する結果」と `report.json` の `criteriaResults`) に出す。アプリの終了コードは合否で変えない (CI は偽のモデルで動かし、この runner では文字認識が動かず問いが 0 問になるため、基準では必ず不合格になる)。

### 今の問いの作り方の結果 (2026-12-02)

bannzai-mbp-3 で端末内のモデルを動かした結果 (issue #147 の PR の本文に全文)。見本の本の 1 ページが 190 文字だった時の録画 (commit 312e305) で測った。この PR は問いの作り方 (`Doquiz/` のうち `Doquiz/DeveloperMenu/` 以外) を変えていないため、main の問いの作り方の結果になる。

| 入力 | 判定 | 問いが 0 問の録画 | 問いの数 | 本文でない画面から作られた問い | 問いの文が答えの形と合わない問い |
| --- | --- | --- | --- | --- | --- |
| 本文の文字列 | 不合格 | 0 | 26 | 2 (奥付の「1872（明治5）年2月初編発行」と「入力、校正、制作にあたったのは、ボランティアの皆さんです」から作った問い) | 7 (疑問文の正誤 5・空欄の無い穴埋め 2) |
| ページの画像 | 不合格 | 4 | 2 | 2 (どちらも奥付の本の名前と著者を引用した「このページのタイトルは何であるか」) | 0 |

外部の LLM で採点した回 (commit 6463090) では、本文の文字列から作った問いのうち、OpenAI は 26 問中 14 問、Gemini は 25 問中 11 問を「合っていない項目がある」とし、どちらも上限の 0.2 を上回った。

## iOS のアプリと共有している部品

`Doquiz/` のうち、画面に依らないファイルだけを `DoquizQualityCheck` のターゲットにも入れている。入れるファイルの一覧は `Doquiz.xcodeproj/project.pbxproj` の `Exceptions for "Doquiz" folder in "DoquizQualityCheck" target` (`membershipExceptions`) が正。共有するファイルが UIKit・SwiftUI を使う型に依るようになったら、macOS のビルド (CI の `quality-check-macos`) が落ちる。

## bannzai-mbp-3 で本物のモデルで動かす

作業用の Mac から `remote-mac` で、push 済みのブランチを向こうに渡して動かす (`remote-mac --help`。2 台の役割は castle の `~/.claude/documents/rules/two-macs-by-tailscale-hostname.md`)。

```sh
remote-mac check bannzai/doquiz
remote-mac run bannzai/doquiz <ブランチか commit> -- '
  set -e
  mkdir -p tmp
  xcodebuild -project Doquiz.xcodeproj -target DoquizQualityCheck -configuration Debug SYMROOT="$PWD/tmp/build" QUALITY_CHECK_SIGNING=Development build > tmp/quality-check-build.log
  tmp/build/Debug/DoquizQualityCheck.app/Contents/MacOS/DoquizQualityCheck --models onDevice,privateCloudCompute --commit "$(git rev-parse HEAD)"
'
```

### 署名

PCC は、アプリの署名に `com.apple.developer.private-cloud-compute` の entitlement が無いと使えない。この entitlement は Apple が許可したアカウントの provisioning profile でしか付けられないため、bannzai-mbp-3 では `QUALITY_CHECK_SIGNING=Development` を付けてビルドし、開発用の証明書と profile で署名する (付けない時と CI は ad hoc の署名で、PCC と Claude は skipped になる)。設定は `DoquizQualityCheck.xcconfig` が正。

- 証明書: bannzai-mbp-3 のログインのキーチェーンにある Apple Development の証明書 (App Store Connect の id `ALDDFQ9DPN`)。秘密鍵は向こうのキーチェーンにだけあり、リポジトリにも 1Password にも置かない。証明書を替えた時は、`scripts/install-quality-check-signing-profile.sh` の証明書の id を書き換えて実行し直す (前の証明書の profile は消して作り直す)
- provisioning profile: `Doquiz.QualityCheck.MacDevelopment` (Mac の開発用。App ID は iOS のアプリと同じ `app.bannzai.doquiz`、端末は bannzai-mbp-3)。向こうの `~/Library/Developer/Xcode/UserData/Provisioning Profiles/Doquiz.QualityCheck.MacDevelopment.provisionprofile` に置き、リポジトリには置かない。期限 (2027-12-15) が切れた時と、`app.bannzai.doquiz` の capability を変えて profile が `INVALID` になった時 (App ID の capability を変えると、その App ID の profile は `INVALID` になる。PR #201 で iOS の配布用の profile がそうなったのを確かめている) は、作業用の Mac で `bash scripts/install-quality-check-signing-profile.sh` を実行して作り直す (App Store Connect の API キーの環境変数が要る。スクリプトのヘッダー)
- App ID を iOS のアプリと同じにしたのは、PCC の capability を有効にした App ID が `app.bannzai.doquiz` だけで、新しい App ID に PCC を付けるには Apple ID のログイン (owner の 2 段階認証) が要るため (App Store Connect の API は PCC の capability を 409 で拒否する。issue #195)。署名した品質チェックのアプリの bundle ID は `app.bannzai.doquiz` になる

- `run` の最後の出力が `report.txt` の中身。ファイルは `remote-mac sync bannzai/doquiz <ブランチか commit>` が出す向こうの worktree の `tmp/quality-check/` にあり、`scp bannzai-mbp-3:<worktree>/tmp/quality-check/report.json tmp/` で手元に取り出せる
- 端末内のモデルは、向こうの Apple Intelligence が有効な時だけ使える。使えない時は `skipped` (「端末内のモデルが使えない」) になる
- PCC (`privateCloudCompute`) は、ad hoc の署名のアプリで 2026-12-01 に動かした時、4 つの組み合わせのどれも `failed` (`FoundationModels.LanguageModelError Code=-1`) になった。2026-12-15 に上の「署名」の形 (`QUALITY_CHECK_SIGNING=Development`) で署名して動かすと、本文の文字列の入力の 6 本の録画のどれも `ok` で、モデルが 40 問を返し、検査を通った問いが 19 問になった (commit 8430491。issue #203 の PR に報告の抜粋)。アプリの署名に entitlement が無い時は動かさず、`skipped` (「PCC を使う許可 (entitlement) がこのビルドに付いていない」) にする。PCC は全部の録画のほかのモデルの後に動かす (PCC で落ちても、それより前の組み合わせの報告を全部の録画で残すため)
- OpenAI と Gemini の API キーは、アプリが環境変数 `OPENAI_API_KEY`・`GEMINI_API_KEY` から読む (値は報告にも出力にも書かない)。キーは 2026-12-02 に owner が bannzai-mbp-3 に用意した。Claude のモデル (`claudeHaiku` と `claudeOpus`) は API キーを使わず、App Attest で呼ぶ (Claude の API キーをアプリに置かない owner の決定。`documents/DIRECTION.md` の 2026-12-14 19:59 の行)。client ID が無い時・アプリの署名に App Attest の entitlement が無い時は `skipped` になる。品質チェックのアプリは、上の「署名」の形でも Claude を使えない (2026-12-15 に bannzai-mbp-3 で確かめた)。署名したアプリで動かすと、client ID がまだ無いため 6 本の録画のどれも `skipped` (「Claude を呼ぶ client ID (App Attest) がまだ無い」) になった。client ID が届いても、次の 2 つで使えない見込み: App ID `app.bannzai.doquiz` の App Attest の capability は有効だが、Mac の開発用の profile `Doquiz.QualityCheck.MacDevelopment` の entitlement に `com.apple.developer.devicecheck.appattest-environment` が入らない (profile の中身で確かめた)。bannzai-mbp-3 で `DCAppAttestService.shared.isSupported` は false だった (署名していない swift のスクリプトで読んだ値で、署名したアプリの中では読めていない)。キーが無い時は、OpenAI と Gemini で問いを作る組み合わせは `skipped` (「API キーが保存されていない」) になり、既定の採点役 (OpenAI) の採点は全部の問いで失敗して不合格になる
- 録画 6 本 × 入力 2 通り × モデルの数だけ組み合わせがあり、問いごとの採点も含めて、端末内のモデル 1 つで (所要時間は下の「材料の量」)
- このアプリのために書いた本 (misaki) の録画は本文が短く、組み合わせごとに問いが 1 問 (選んだ種類の先頭) しか作られない。青空文庫の本の録画は本文が約 3000 文字で、問いが 3〜4 問作られる。1 つの種類だけを確かめる時は `--question-kinds summaryTrueFalse` のように絞って動かす

## 指示の文の候補を比べる

問いを作る指示の文 (`Doquiz/Quiz/QuizPrompt.swift` の `QuestionPromptCandidate`) と、答えを判定する指示の文 (`JudgementPromptCandidate`) は、名前の付いた候補として並べてある。`original` は 2026-12-10 の main の文で、直した候補と比べる基準として文を変えずに残す。配るビルドは `releasedQuestionPromptCandidate`・`releasedJudgementPromptCandidate` だけを使い、開発用のビルドの開発者メニューの「問いを作る指示の文の候補」「答えを判定する指示の文の候補」で選べる (選んだ候補は、選んだモデルで使う。PCC も含む)。

```sh
# 録画から問いを作るのを、2 つの候補で比べる (端末内のモデルで、本文の文字列の入力だけ)
DoquizQualityCheck --models onDevice --inputs pageText --question-prompt-candidates original,readableQuestion --skip-judgement-samples
# 判定の見本だけを、4 つの候補で 5 回ずつ判定する (録画の通しを飛ばす)
DoquizQualityCheck --models onDevice --skip-recordings --judgement-prompt-candidates original,listedMismatches,pointsBeforeVerdict,pointsBeforeVerdictWithoutQuestionText --judgement-repetitions 5
```

- 候補を足す時は、`Doquiz/Quiz/QuizPrompt.swift` の `QuestionPromptCandidate` か `JudgementPromptCandidate` に値を足し、指示の文 (`questionInstructions`・`judgementInstructions`) に分岐を足す。判定の候補が出力の形を変える時は、`Doquiz/Quiz/FoundationModelsQuizEngine.swift` の `judgeAnswer` の出力の形の分岐にも足す。開発者メニューと品質チェックの引数は、列挙型の値の一覧から作るため足さない
- bannzai-mbp-3 で比べる時は、上の 2 つのコマンドを、上の「bannzai-mbp-3 で本物のモデルで動かす」の `remote-mac run` の最後の行の代わりに、`tmp/build/Debug/DoquizQualityCheck.app/Contents/MacOS/DoquizQualityCheck` と `--commit "$(git rev-parse HEAD)"` を付けて置く (`DoquizQualityCheck` の部分を置き換える)。報告は同じ節のとおり `report.txt` と `report.json` で読む
- 判定の見本は、場合 6 つ (逆の意味・一部だけ・同じ意味の言い換え・関係の無い答え・意味の無い文字・問いの写し) × 問いの種類 2 つ (穴埋め・記述) × 問いの文の長さ 2 つ (短い・長い) のどの組み合わせにも 1 件以上ある (`DoquizTests/JudgementSamplesTests.swift`)。期待する判定は、同じ意味の言い換えだけを合っているとし、ほかを合っていないとする (一部だけ合っている答えの扱いは `documents/DIRECTION.md` の「決めたこと」の 2026-12-10 の行)
- 報告の「答えの判定の見本」の表は、「期待どおりだった回数 / モデルが判定した回数」。モデルが判定を返せなかった回は、判定した回数に入れず「失敗」の欄に数える。安全の検査に当たって別の候補で判定し直した回 (`Doquiz/Quiz/FoundationModelsQuizEngine.swift` の `judgeFallingBackOnGuardrailViolation`) は、配るビルドと同じく判定し直した結果を判定した回数に数え、判定し直しも当たった時だけ「失敗」に数える。owner が実機で見た問い (`ownerReportedJudgementSampleQuestionID`) の見本だけの回数も別の欄に出す
- 回りくどいとして捨てた問い (検査で捨てた穴埋めでない問いのうち、捨てた理由によらず `Doquiz/Quiz/QuestionAcceptance.swift` の `isVerboseQuestionText` に当たる問い) の数は、「合格の基準に対する結果」の表の「回りくどいとして捨てた問い」に、問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) ごとに出る

## 本文から大量に問いを作る

録画と文字認識を通さずに、`QualityCheckCorpus/` の本文 (青空文庫の作品と環境白書の節。出典と利用の条件は `QualityCheckCorpus/README.md`) の文字列から、配るビルドと同じ `FoundationModelsQuizEngine.makeQuestions` で問いを作り、問い 1 問ごとの結果と数の表を出す。採点役のモデルは呼ばない (`--models`・`--grader-model` などの録画と採点の引数とは同時に指定できない)。

```sh
# 先頭の 20 回の読書だけ、2 つの候補で
DoquizQualityCheck --corpus QualityCheckCorpus --corpus-reading-limit 20 --question-prompt-candidates original,readableQuestion --commit "$(git rev-parse HEAD)"
```

- 本文は、本文ごとに 8000・4000・1600 文字までの読書に段落の切れ目で区切り、本文どうしを交互に並べる (`Doquiz/DeveloperMenu/QualityCheckCorpus.swift` の `qualityCheckCorpusReadings`)。前の読書の本文として、同じ本文の 1 つ前の読書を渡す。問いの種類は読書ごとにずらし、どの種類も同じくらい作られるようにする
- 出力先 (`--output`。既定は `tmp/quality-check`) に、問い 1 問ごとの結果 (`corpus-attempts.jsonl`。モデルが返した問い・検査で捨てた理由・失敗・問いの区間の本文) と、指示の文の候補ごと・問いの種類ごとの数の表 (`corpus-report.txt`) を書く。読書 1 回ごとに追記するため、途中で止まっても同じ引数で動かし直すと続きから作る。作った条件 (モデル・commit・問いの種類) は `corpus-conditions.json` に書き、違う条件で同じ出力先を使うと、結果を混ぜずに終了コード 1 で終わる。最初から作り直す時は出力先を変える
- bannzai-mbp-3 では、上の「bannzai-mbp-3 で本物のモデルで動かす」の `remote-mac run` の最後の行を、`tmp/build/Debug/DoquizQualityCheck.app/Contents/MacOS/DoquizQualityCheck --corpus QualityCheckCorpus --corpus-reading-limit <回数> --output tmp/quality-check-corpus --commit "$(git rev-parse HEAD)"` に置き換える。`remote-mac run` は 2 時間で止まるため、`--corpus-reading-limit` を増やしながら同じ出力先で何回かに分けて動かす。結果は `scp bannzai-mbp-3:<worktree>/tmp/quality-check-corpus/corpus-attempts.jsonl tmp/` で手元に取り出す
- 問いを作るモデルは既定が端末内のモデルで、`--corpus-model privateCloudCompute` で PCC にする (選べるのは端末内のモデルと PCC だけ。どちらも従量課金の外部の API ではないため)。PCC は上の「署名」の形 (`QUALITY_CHECK_SIGNING=Development`) でビルドした時だけ使え、使えない時は問いを作らずに終了コード 1 で終わる。モデルは `corpus-conditions.json` の条件に入るため、端末内のモデルと PCC の結果は別の出力先に作る
- PCC には利用の上限がある (bannzai-mbp-3 では 2026-12-16 に、2 つのプロセスで合わせて約 330 問を作った所で `Usage quota reached (userDeviceRateLimit)` が返り、その後の問いはすべて失敗した)。上限に当たると、その読書の結果を書かずに終了コード 3 で止まり、上限が戻る日時 (モデルが返した時) を標準エラーに出す。上限が戻った後に同じ引数で動かすと、止まった読書から続ける。読書ごとに指示の文の候補をすべて作ってから次の読書に進むため、直す前と直した後の候補は 1 つの実行で同じ出力先に作る (別のプロセスに分けると、上限で止まった時に 2 つの候補の読書の範囲がずれる)
- CI (`quality-check-macos` の job) は偽のモデルで 6 回の読書だけを動かし、表が出ること、動かし直しても結果が変わらないこと、違う条件・切れた結果・読めない本文の時に終了コード 1 で終わることを確かめる

### 問いを読んで良し悪しを付ける

利用者に出る問いのうち悪い問いの割合は、アプリの検査 (`Doquiz/Quiz/QuestionAcceptance.swift` の `questionRejectionReason`) と別に、問いを人か agent が読んで数える。問いを作ったモデルにも、外部の LLM の API にも付けさせない (端末内のモデルの採点は良し悪しを分けられなかった。外部の API は呼ぶ回数を増やさない。issue 186)。

```sh
# 利用者に出る問いから、種類ごとに 80 問ずつ (足りない種類は全部) を選び、読む人に渡す batch-NN.jsonl と、伏せた値を引く key.jsonl を書く
python3 scripts/quality-check-question-review.py sample tmp/corpus-attempts.jsonl QualityCheckReviews/<名前> --seed <名前>
# 読む人が書いた labels-NN.jsonl を確かめ、種類ごと・類型ごとの悪い問いの割合の表を出す
python3 scripts/quality-check-question-review.py summarize tmp/corpus-attempts.jsonl QualityCheckReviews/<名前>
```

- 読む人には、`batch-NN.jsonl` と下の類型の定義だけを渡す (agent に渡す依頼の文は `QualityCheckReviews/reviewer-prompt.md` の `{REPOSITORY}`・`{BATCH}`・`{LABELS}` を置き換えたもの)。どの指示の文の候補・どの版・どの本文が作った問いかは伏せる (`key.jsonl` は読む人に渡さない)。agent に読ませる時は、問いを作った・検査を直したセッションと別の、新しい agent (会話を引き継がないもの) に batch ごとに渡す
- 読む人は、問い 1 問ごとに `labels-NN.jsonl` に `{"id": "q001", "verdict": "good" か "bad", "categories": [類型の ID], "note": "悪い時の理由 1 文"}` を 1 行で書く。悪い問いには類型を 1 つ以上付け、良い問いには付けない
- 読む時に見るのは、問いの種類・問いの文・選択肢・模範の答え・根拠の引用と、モデルに渡した本文の全部 (今回の読書の本文と前の読書の本文)。根拠の引用が渡した本文にあることはアプリの検査が確かめている。問いは前の読書の本文からも作る仕様 (`documents/DIRECTION.md` のクイズの行) のため、前の読書の本文から作った問いも、それだけでは悪い問いにしない
- 全体の割合は、種類ごとの割合を利用者に出る問いの種類ごとの数で重み付けして求める (種類ごとに同じ数を選ぶため)
- 指示の文か検査を直した前と後を比べる時は、次の順に進める
  1. 直す前と直した後の問いを、同じ `--corpus-reading-limit` で作る (指示の文の候補は `--question-prompt-candidates` で選ぶ)。利用者に出る問いの数も比べる (検査で捨てすぎていないかを見るため)
  2. 読む前に、合格とする割合と数をファイルに書く。読んだ後に合格の条件を変えない
  3. 直した後の問いから、新しい `--seed` で選ぶ。前との差が小さい種類は、`--kind-count summaryTrueFalse=170` のように読む数を増やす (85 問を 2 回読んだ直す前の要約の正誤が 44.7% と 50.6% で、この幅より小さい差は 85 問では分からない。2026-12-13 の実測)
  4. `summarize` の表を前と並べる。読んだ後に検査を足した時は、足した検査が捨てる問いを `rejected-by-added-check.jsonl` (`readingID`・`questionPromptCandidate`・`questionPlanIndex` を持つ行) に書くと、その問いを除いた表も出る。検査の規則は、その回の 1 問ごとの良し悪しを見る前に決める (見てから決めると、その回の問いにだけ合う規則になる)
- 読んだ結果 (`batch-NN.jsonl`・`labels-NN.jsonl`・`key.jsonl`) は、問いを作った実行の結果 (`corpus-attempts.jsonl`・`corpus-report.txt`) と一緒に `QualityCheckReviews/<名前>/` に置き、次に指示の文や検査を変えた時に同じ形の問いを探せるようにする

悪い問いの類型 (ID と定義)。問いの種類の答え方は、四択 (`comprehension`) は 4 つから 1 つ選ぶ、要約の正誤 (`summaryTrueFalse`) は文が本文に合うかを「正しい」「誤り」で答える、穴埋め (`fillInTheBlank`) は空欄に入る 1 語を書く、記述 (`written`) は文で答える。

| ID | 類型 | 当てはまる問い |
| --- | --- | --- |
| `answerFormMismatch` | 答えの形で答えられない | 問いの文が、その種類の答え方で答えられる形でない。要約の正誤の文が答えを書く・挙げるよう頼む (例: 「…をすべて挙げてください。」に「正しい」「誤り」で答える)、要約の正誤の文が疑問文で何が正しいかが決まらない、四択の問いの文と選択肢が噛み合わない、穴埋めの空欄に 1 語で入らない |
| `unclearQuestion` | 何を聞いているか分からない | 本文を読んだ人でも、何を答えればよいかが決まらない。指す先の無い「この」「それ」、本文に書かれていない前提、壊れた文 |
| `answerNotInText` | 本文に答えが無い | 渡した本文から答えを決められない。本文に無い知識・推測が要る |
| `wrongModelAnswer` | 模範の答えが誤り | 本文に照らすと、模範の答え (要約の正誤では「正しい」「誤り」の別) が誤っている |
| `multipleCorrectAnswers` | 正解が 2 つ以上ある | 四択で模範の答えのほかにも本文に合う選択肢がある。穴埋めで模範の答えのほかの語も同じく本文に合う |
| `copiedText` | 本文をほぼ写しただけ | 要約の正誤の文・四択の正解の選択肢・記述の模範の答えが、本文の長い文 (おおむね 40 文字以上) をほぼそのまま写していて、要点をつかめたかを確かめていない (例: 要約の正誤の「犍陀多の無慈悲な心が、元の地獄へ落ちてしまったのは、…」。Pull Request 184 の「やらないこと」の形) |
| `answerableWithoutReading` | 本文を読まずに答えられる | 一般の知識だけで答えが決まる。正解の選択肢だけが目立つ。問いの文に答えが書いてある |
| `trivialDetail` | 理解と関係の無い細部を聞く | 図表の番号・出典・注・書誌・数値の桁など、本文の理解を確かめない所を聞く |
| `other` | そのほか | 上のどれにも当たらない悪い問い (`note` に理由を書く) |

### 本文を集め直す

`QualityCheckCorpus/` は `scripts/collect-quality-check-corpus.py` が言語モデルを通さずに決まった規則で書く (規則と数はスクリプトの定数とヘッダーが正。テストは `scripts/test_collect_quality_check_corpus.py`)。青空文庫の作品の一覧の CSV から、著作権の切れた新字新仮名の作品を、評論・実用・講演・随筆・記録を半分以上にして、著者ごとに 2 作品まで選ぶ。1 つの本文は 12000 文字までにする。本文はリポジトリに置き、配るアプリには入れない (同じ本文で前後を比べるため・bannzai-mbp-3 が取得し直さなくて済むため)。

```sh
python3 scripts/collect-quality-check-corpus.py tmp/corpus-cache QualityCheckCorpus
```

## 実機から送られたフィードバックから問いを作り直す

owner が実機の doquiz (開発用か TestFlight のビルド) で、開発者メニューの「フィードバック」をオンにして読み、おかしな問いのクイズの画面か履歴の読書の画面で「フィードバック」を押すと、`doquiz-feedback-<日時>.zip` ができて共有シートが開く。zip の中は 1 つのディレクトリで、`feedback.json` (メモ・アプリの版とビルド番号・OS の版・ボタンを押した時のビルドが使う問いと判定の指示の文の候補・ボタンを押した時の本の出題の設定・取り込みで抽出した本文・同じ本の前の読書の本文 (問いを作る入力に入るため)・全部の問いと答えと判定・押した問いの番号。形は `Doquiz/Feedback/Feedback.swift` の `Feedback`) と、読書中に取り込んだ画面の動画 `reading.mp4` (残っている時だけ) が入る。

- 受け取った zip は、作業する Mac のリポジトリの `tmp/feedback/` に置く (`tmp/` は git 管理外)。本のページが写るため、リポジトリ・issue・Pull Request に置かず、テストの材料にもしない
- 品質チェックのアプリに `--feedback` で zip (か、展開したディレクトリ) を渡すと、動画から本文を抽出し直し、選んだ問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) ごとに問いを作り直して、フィードバックに入っていた本文・問いと並べた報告を `--output` のディレクトリの `feedback-report.json` と `feedback-report.txt` に書く。見本の録画と判定の見本は動かさない。zip は一時ディレクトリに展開し、終わる時に消す
- 本文はページごとに、作り直した本文とフィードバックの本文を並べ、同じか違うかを出す (取り込みの間隔や画面の切り替わりで、ページの区切りがずれることがある)
- 動画が無いフィードバック (動画を消した後の読書から送った時) は、問いを作り直さず、どの組み合わせも理由を書いて飛ばす
- 出題の設定 (問いの種類・問いの作り方の指示) は、問いを作った後に変えてから履歴で送ると、問いを作った時の設定と違う。報告の問いの種類と見比べて確かめる

```sh
mkdir -p tmp/feedback
mv ~/Downloads/doquiz-feedback-*.zip tmp/feedback/
# 端末内のモデルで、フィードバックを送った時と同じ指示の文の候補で作り直す (候補の名前は feedback.json の questionPromptCandidate)
DoquizQualityCheck --models onDevice --inputs pageText --question-prompt-candidates original --feedback tmp/feedback/doquiz-feedback-20261213-073500.zip --output tmp/feedback-replay
```

bannzai-mbp-3 で動かす時は、push 済みのブランチを上の「bannzai-mbp-3 で本物のモデルで動かす」のとおりに渡し、zip は push せずに、向こうの worktree (`remote-mac sync bannzai/doquiz <ブランチか commit>` が出す) に `ssh bannzai-mbp-3 mkdir -p <worktree>/tmp/feedback` で置き場を作って `scp tmp/feedback/<zip> bannzai-mbp-3:<worktree>/tmp/feedback/` で置いてから、`remote-mac run` の最後の行を上のコマンド (`DoquizQualityCheck` は、ビルドした `tmp/build/Debug/DoquizQualityCheck.app/Contents/MacOS/DoquizQualityCheck` にする) に置き換えて動かす。

## 偽のモデルで動かす (CI と同じ)

```sh
DoquizQualityCheck --fake-model --output tmp/quality-check
```

偽のモデル (`PageQuotingQuizEngine`) はページごとに本文の最初の行を引用した記述の問いを 1 問作る。本文の抽出は本物 (Vision) を使う。本文の抽出に失敗した画像は、失敗の説明を標準エラーに 1 行ずつ書く。

## 引数

引数の一覧と既定の値は `Doquiz/DeveloperMenu/QualityCheckOptions.swift` の `qualityCheckOptions` の document コメントが正。
