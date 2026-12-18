# 読んで良し悪しを付けた問い

端末内のモデルが `QualityCheckCorpus/` の本文から作った問いを、問いを作っていない agent が読んだ結果 (issue https://github.com/bannzai/doquiz/issues/186 )。ファイルの形と付け方は `documents/quality-check-macos.md` の「問いを読んで良し悪しを付ける」。

| フォルダ | 読んだ問い |
| --- | --- |
| `before` | 直す前 (`readableQuestion`)。234 回の読書 |
| `after-first` | 1 回目に直した後。183 回の読書。要約の正誤の割合が直す前より上がったため、この版の指示の文は配らない |
| `summary-holdout` | 要約の正誤だけ。`before` と `after-first` で読まなかった問いを混ぜ、どちらの問いかを伏せて読んだ (`key.jsonl` の `questionPromptCandidate` が `readableQuestion` なら `before`、`answerableQuestion` なら `after-first`) |
| `after-second` | 2 回目に直した後 (`answerableQuestion`)。234 回の読書。穴埋めの割合が直す前より上がったため、活用する言葉を答えにした穴埋めを捨てる検査 (`fillInTheBlankAnswerInflected`) を足した。`rejected-by-added-check.jsonl` は、読んだ問いのうちこの検査が捨てる問い |
| `after-third` | その検査を足した版。234 回の読書。穴埋めが 43 / 75 (57.33%) で直す前の 47 / 82 (57.32%) をわずかに上回ったため、1 文字・ひらがなだけ・数を答えにした穴埋めを捨てる検査 (`fillInTheBlankAnswerMinor`) を足した |
| `after` | 配る版。その検査も足した版で 234 回の読書から作り直した。四択・穴埋め・記述の割合は直す前より下がり、要約の正誤は 90 / 170 (52.9%) で直す前の 81 / 170 (47.6%、`summary-holdout` の分を含む) を上回った |
| `pcc-mixed` | PCC (`--corpus-model privateCloudCompute`) で、同じ実行ファイル (commit 4618a3b) が 2 つの指示の文を作った 87 回の読書。直す前は `readableQuestion` を 17cb903 の検査で見直して通った問い (`corpus-attempts.jsonl` の `beforeStatus` が `shown`)、直した後は `answerableQuestion` の `accepted`。2 つを混ぜ、版を伏せて 10 の agent が読んだ (`key.jsonl` の `group` が版)。選び方は `sample.py`、集計と判定は `aggregate.py` (結果は `aggregate.txt`)。重み付けした悪い割合は直す前 28.78%・直した後 23.50% で、4 種類とも直した後が高くない |
| `summary-reread` | 要約の正誤だけ。`before` (`summary-holdout` の `readableQuestion` を含む)・`after-third`・`after` で読んだ 170 問ずつを混ぜ、同じ 10 の agent が版を伏せて読み直した。問いの文は `key.jsonl` の `source` のフォルダの `sourceID` の行にある。悪い問いは 83・81・101 問 |
