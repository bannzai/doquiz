# 品質チェックの本文

品質チェックの macOS アプリ (`DoquizQualityCheck`) が、録画と文字認識を通さずに問いを大量に作る元の本文。配るアプリには入らない (`Doquiz/` の外に置く)。
使い方は `documents/quality-check-macos.md` の「本文から大量に問いを作る」。

- `sources.json`: 本文 1 件ごとの出典の URL・利用の条件・確かめた日・(青空文庫は) 著者の没年と、底本・入力者・校正者の行 (`attribution`)
- `texts/<id>.txt`: 本文。段落ごとに改行で区切り、ルビと注記と図表を除いた

このディレクトリは `scripts/collect-quality-check-corpus.py` が書く。手で編集しない。作り直す時は次を実行する (取得したファイルは `tmp/corpus-cache` に置き、次からは取得し直さない)。

```sh
python3 scripts/collect-quality-check-corpus.py tmp/corpus-cache QualityCheckCorpus
```

## 出典と利用の条件

- 青空文庫 (https://www.aozora.gr.jp/ ) の、著作権の保護期間の切れた作品。青空文庫収録ファイルの取り扱い規準 (https://www.aozora.gr.jp/guide/kijyunn.html ) に従い、各作品の底本・入力者・校正者の記載を `sources.json` の `attribution` に残している。本文はルビと注記を除き、先頭から決まった文字数までに切り詰めた
- 環境省「環境・循環型社会・生物多様性白書」(令和4〜7年版) の HTML 版の節。公共データ利用規約 (第1.0版) (PDL1.0。https://www.digital.go.jp/resources/open_data/public_data_license_v1.0 ) で利用する。各節の出典と「加工して作成」の表示は `sources.json` の `attribution` にある。本文の段落だけを取り出し、図表の参照と脚注の印を除き、先頭から決まった文字数までに切り詰めたもので、環境省が作成したままの文ではない
