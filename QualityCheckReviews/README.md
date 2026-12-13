# 読んで良し悪しを付けた問い

端末内のモデルが `QualityCheckCorpus/` の本文から作った問いを、問いを作っていない agent が読んだ結果 (issue https://github.com/bannzai/doquiz/issues/186 )。ファイルの形と付け方は `documents/quality-check-macos.md` の「問いを読んで良し悪しを付ける」。

| フォルダ | 読んだ問い |
| --- | --- |
| `before` | 直す前 (`readableQuestion`)。234 回の読書 |
| `after-first` | 1 回目に直した後。183 回の読書。要約の正誤の割合が直す前より上がったため、この版の指示の文は配らない |
| `summary-holdout` | 要約の正誤だけ。`before` と `after-first` で読まなかった問いを混ぜ、どちらの問いかを伏せて読んだ (`key.jsonl` の `questionPromptCandidate` が `readableQuestion` なら `before`、`answerableQuestion` なら `after-first`) |
| `after` | 配る版 (`answerableQuestion`)。234 回の読書 |

`after/rejected-by-added-check.jsonl` は、問いを作った後に足した検査 (`fillInTheBlankAnswerInflected`) が捨てる問い。
