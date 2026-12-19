## 判断の根拠

- 仕様・機能・デザインの判断は `documents/DIRECTION.md` (方向性の文書) を根拠にする。文書に無い問いは可逆な方に決めて、同文書の「決めたこと」に記録する
- プロダクト固有の言葉の意味は `documents/DIRECTION.md` の「用語」で確かめる

## 検証方法

ビルド・テスト・Simulator・ブラウザでの動作確認は外部マシンで行う。agent は owner の作業用の Mac で xcodebuild・iOS Simulator・ブラウザを起動しない (`documents/adr/0001-verify-on-external-machines.md`)。xcodebuildmcp・xcode MCP のビルドと実行、`sim-boot`、`make build-ios`・`make ios`・`make test` も同じ扱いにする。

- ビルド・単体テスト・UI テスト: `.github/workflows/ci.yml` (runner は Xcode 27 が入っている `xcode-27`) で確かめる。ビルドとテストの job (`build-and-test`・`quality-check-macos`) は macOS の runner を 5 分以上使うため PR の push では動かない。変更を push してから `gh workflow run ci.yml --ref <ブランチ>` で起動し (マージの前には auto-merge-pr.sh が PR の head で起動して成功を確かめる)、`gh run list --workflow ci.yml --branch <ブランチ> --event workflow_dispatch --limit 1 --json databaseId,headSha` で run を特定して `gh run view <run ID> --json status,conclusion` で完了を待つ。失敗した時は `gh run view <run ID> --log-failed` でログを読む
- 画面の見た目: 確かめたい画面を `DoquizUITests` の UI テストで開いて `XCTAttachment(screenshot:)` で添付し、上の ci.yml の手動起動の run の artifact (テストを分けた job ごとに 1 つで、名前は `screenshots-` に job の名前が続く) を `gh run download <run ID> -p 'screenshots-*' -D tmp/screenshots` で取り出して見る。UI に影響する変更は、この画像を PR に貼ってから完了と報告する
- 画面を操作しながらの確認: `/ios-simulator` skill を起点にし、リポジトリが public の間は、特別な理由がない限り simtunnel (GitHub Actions の macOS runner 上のリモート iOS Simulator) で行う。ローカルの simulator (sim-boot) には倒さない。issue や手順書にローカル前提の記述 (`make ios` 等) があっても、それだけではローカルに倒す理由にしない
  - 手順: 確かめるブランチを push してから `SIMTUNNEL_REPO=bannzai/doquiz ~/ghq/github.com/bannzai/simtunnel/local/simtunnel up <セッション名> --ref <ブランチ> --wait` で起動する (`--ref` を省くと main がビルドされる)。caller workflow は `.github/workflows/simulator-session.yml` (runner は Xcode 27 が入っている `xcode-27`)。セッション名は `doquiz-<worktree 名>` (例: `doquiz-issue-12`) にする。操作とスクリーンショットは `/ios-simulator` skill の `scripts/ios-wda.sh --session <セッション名>` で行う。終わったら `SIMTUNNEL_REPO=bannzai/doquiz ~/ghq/github.com/bannzai/simtunnel/local/simtunnel down <セッション名>` で閉じる (macOS runner の並列の枠を CI と共有するため放置しない)
  - `gh secret list -R bannzai/doquiz` に `TS_OIDC_CLIENT_ID` と `TS_OIDC_AUDIENCE` が無い間は、セッションが Tailscale の認証で失敗する。その間は上の UI テストとスクリーンショットで確かめる
  - 到達しにくい状態 (読書の記録がある状態・回答の履歴がある状態等) は、DEBUG ビルドだけの開発者メニューで作る。開き方: 起動直後の画面の右上にある工具のボタン (accessibility identifier は `developer_menu_entrance`) を押す。メニューの「見本のデータを入れる」で本・終えた読書の記録・ページ・4 種類の問い・合っている回答と合っていない回答が入り (何回押しても見本は 1 組)、「保存データを全部消す」で保存データが 0 件になる。「読書の取り込みを 偽物と実物で切り替える」(accessibility identifier は `developer_menu_toggle_fake_reading`) を押すと、本の画面の「読書を始める」が画面共有の選択画面を出さずに偽の取り込みで始まる (iOS Simulator は画面の取り込みを使えないため、読書中の画面はこの切り替えで開く。操作の例は `DoquizUITests/ReadingTests.swift`)。その下の「偽の取り込みを 途中で止めるかを切り替える」(`developer_menu_toggle_interrupts_fake_reading`) も押すと、偽の取り込みが 2 秒ほどで途中で止まり、取り込みが途中で止まった時の案内を確かめられる。その下の「偽の取り込みを 始める前に止めるかを切り替える」(`developer_menu_toggle_holds_fake_reading_start`) を押すと、偽の取り込みが本の画面の「止めている偽の取り込みを始める」(`developer_menu_open_fake_reading_start_gate`) を押すまで始まらず、取り込みを始めている途中の本の画面 (戻るボタンが無く「読書を始める」と履歴への入口を押せない) を確かめられる (操作の例は `DoquizUITests/ReadingTests.swift`)。「クイズを 実物と偽物の動きで順に切り替える」(`developer_menu_cycle_fake_quiz_behavior`) を押すたびに、読書を終えた後のクイズが、実物 (端末内のモデル)・問いを返す・問いを返さない・モデルが使えない・作るのに失敗する・判定に失敗する、の順に切り替わる (今の動きは `developer_menu_fake_quiz_behavior_state` に出る。端末内のモデルを呼ばずにクイズの画面を開く時は「問いを返す」にする。操作の例は `DoquizUITests/QuizTests.swift`)。その下の「端末内のモデルが使えるか」の 5 つのボタン (accessibility identifier は `developer_menu_quiz_availability_` に `real`・`available`・`deviceNotEligible`・`appleIntelligenceNotEnabled`・`modelNotReady` を続けたもの) を押すと、端末内のモデルが使えるかを偽の値に切り替えられ、使えない時の案内と「読書を始める」を押せない状態を確かめられる (切り替えた値は、実機で設定を変えた時と同じく、ホーム画面へ出て戻った時に画面に出る。使えない間は 5 秒ごとにも確かめ直す。UI テストの起動は偽の「使える」から始まる。操作の例は `DoquizUITests/QuizUnavailableTests.swift`)。そのさらに下の「購入を 実物と偽物の動きで順に切り替える」(`developer_menu_cycle_fake_purchase_behavior`) を押すたびに、本の一覧の「購入のプランを見る」(`purchase_entrance`) から開く購入の画面が、実物 (RevenueCat)・商品を返す・商品を取得できない・トライアル中・購入済み・購入を取り消す・購入と復元に失敗する・購入が保留になる・開いた後に購入済みに変わる・取得し直すと購入済みに変わる、の順に切り替わる (今の動きは `developer_menu_fake_purchase_behavior_state` に出る。「購入を取り消す」では、購入のボタンを押すと購入の画面に「偽の購入の確認で取り消す」(`developer_menu_cancel_fake_purchase`) が出て、押すまで購入の処理が終わらない。「購入のプランを見る」は読書の記録が 1 件でもある時だけ本の一覧に出るため、先に「見本のデータを入れる」を押す。iOS Simulator では App Store の商品を取得できず、UI テストの起動は RevenueCat の SDK を初期化しないため、購入の画面はこの切り替えで開く。操作の例は `DoquizUITests/PurchaseTests.swift`)。メニューの一番下の「見本の読書の画面を開く」(`developer_menu_open_sample_reading`) は、正解の本文が分かっている見本の本を、横書きか縦書き・ルビ・ページ番号を選んで電子書籍のアプリのようにめくって読む画面を開く (この画面の録画を `.github/workflows/sample-reading-recording.yml` が作り、録画から問いまでを通しで動かす `runSampleReadingPipeline` のテストが使う。操作の例は `DoquizUITests/SampleReadingTests.swift`)。同じ画面の一番下の「読書アプリを模倣した見た目と台本」(`sample_reading_app_looks_entrance`) で開く一覧の「読書アプリを模倣した見た目で読む」から、並べ方 (横にめくる・縦にスクロール・縦書きでめくる)・背景・字の形・文字の大きさを変えた見た目 (`Doquiz/DeveloperMenu/SampleReadingAppLook.swift` の `sampleReadingAppLooks`) で、見本のビジネス書か技術書を読める (accessibility identifier は `sample_reading_look_` に見た目の id を続けたもの)。その下の「台本を再生する」は、doquiz から読書アプリへ移って読み doquiz に戻る・速くめくる・進んで戻る・めくりかけて止める・メニューや通知を重ねる・別のアプリに移る・速く払う・約 10 分かけて長く読む、を組み合わせた台本 (`Doquiz/DeveloperMenu/SampleReadingScenario.swift` の `sampleReadingScenarioRecordings`) を自動で再生し、録画の workflow がその録画 (`sample-reading-scenario-<読み方>-<本>-<見た目>.mp4`) も作る。台本の録画はリポジトリに入れず GitHub の Release に置き (`-f publish_release=true` で起動すると上げる)、取得元とハッシュの一覧 `DoquizTests/SampleReadingRecordings/sample-reading-scenario-recordings.json` だけを commit する。テストの前に `bash scripts/fetch-sample-reading-scenario-recordings.sh` が一覧のとおりに取り出してハッシュを確かめる。録画を正解と比べて合わない所の一覧を出すテストは `DoquizTests/SampleReadingScenarioRecordingTests.swift`、録画を使わない比べ方と台本のテストは `DoquizTests/SampleReadingAppLookTests.swift`。UI テストからの開き方と操作の例は `DoquizUITests/DeveloperMenuTests.swift`、見本の中身は `Doquiz/DeveloperMenu/DeveloperMenuSampleData.swift`
- リポジトリが private に変わった時: GitHub-hosted の macOS runner と simtunnel を使わず、`/devin-macos-e2e` skill の Devin の macOS セッションで確かめる。台本の録画の取り出し (`scripts/fetch-sample-reading-scenario-recordings.sh`) は認証なしの Release の URL を使うため、private の間は取り出せず、録画を正解と比べるテストが落ちる
- 外部マシンで確かめられない項目: 他のアプリ (Kindle 等) の画面の取り込み、端末内モデル (Foundation Models) と PCC (Private Cloud Compute) でのクイズ生成、実際の書籍の縦書き・ルビの OCR 精度。これらに触れる実装は、取り込み・OCR・クイズ生成を差し替えられる境界にして、CI では固定の画像と偽の生成器でテストする。実物での確認は実装 issue の完了条件に入れず、「ユーザー作業の一覧」issue の「実機・実環境での確認」に書く
- owner が手元で触る入口: `make` (iOS Simulator にインストールして起動)、`make install-device` (接続中の iPhone にインストールして起動)。agent は実行しない

## Xcode プロジェクトの構成

- `Doquiz.xcodeproj` を唯一の正とする。プロジェクト構成は Xcode の GUI か `project.pbxproj` の直接編集で変える
- Swift ファイルは `Doquiz/`・`DoquizTests/`・`DoquizUITests/`・`DoquizQualityCheck/` に置くだけで、それぞれのターゲットのビルドとテストの対象になる (フォルダ同期。`project.pbxproj` の `PBXFileSystemSynchronizedRootGroup`)。ファイルの追加・移動・削除で `project.pbxproj` を編集しない。例外は、`Doquiz/` のファイルを品質チェックの macOS アプリ (`DoquizQualityCheck`) と共有する時と、共有しているファイルを移動・削除する時で、`project.pbxproj` の `Exceptions for "Doquiz" folder in "DoquizQualityCheck" target` の一覧を直す (`documents/quality-check-macos.md`)
- `xcodegen generate` を実行しない。`project.yml` をリポジトリに置かない (機械検査: `bash ~/.agents/skills/create-new-app/scripts/check-setup.sh --root .` の `xcode-project-source` 項目)

<!-- ai-review-config begin -->
<!--
このブロックは自動生成です。直接編集せず、テンプレートを更新してから再生成してください。
内容は AI コードレビュー時の挙動指示であり、コードベース自体への規約ではありません。
-->

## レビュー時の応答スタイル

- 応答は日本語で行う

## レビュー範囲外

以下は自動レビューで指摘しない (別の検出経路があるため):

- コンパイルエラー・型エラー (ローカル/CI のビルドで検出される)
- Lint/フォーマット違反 (リンター・フォーマッターで検出される)
<!-- ai-review-config end -->
