# 6 つのモデルを同じ本文で比べた問い

同じ本文 (`QualityCheckCorpus/` の先頭 87 回の読書) から、6 つのモデル (端末内・PCC・Claude Haiku・Claude Opus・OpenAI・Gemini) で今の頼み方の問いを作り、
作り手を伏せて読んだ結果 (issue https://github.com/bannzai/doquiz/issues/244 )。数え方と読む数は issue 186 (`../pcc-mixed`) と同じ。

## 2026-12-20 の測定

- 比べた読書は 55 回。PCC は bannzai-mbp-3 で 24 読書、作業用の Mac で続きの 31 読書を作った所で、2 台とも PCC の利用の上限 (`Usage quota reached`) に当たった。上限は翌日まで戻らず、6 つのモデルの全部に結果のある 55 読書で比べた (ほかの 5 つのモデルの 87 読書分の問いも各フォルダに残している)
- 読み手は Claude Sonnet 5.5 (6 つのモデルのどれでもない)。batch 1 つに 1 つの読み手を当てた
- 同じ入力の問いに違う判定が付いた 13 組と、レビューで判定の誤りを指摘された 4 問は、別の読み手が作り手を伏せたまま読み直した (手順の 4)
- 読んだ数は issue 186 と同じ上限 (四択・記述 85、要約の正誤 170、穴埋め 100) で、利用者に出る問いがそれより少ない種類は全部を読んだ。結果は `aggregate.md`

## もう一度測る手順

新しく作った問いで測る時は、このフォルダではなく新しいフォルダ (例: `QualityCheckReviews/model-comparison-<日付>`) に 6 つのモデルのフォルダを置き、下の手順のフォルダの引数をそのフォルダにする。このフォルダには読んだ結果 (`review/labels-*.jsonl`) があるため、問いが変わると `sample.py` は選び直しを止め、Claude の workflow も結果を作った条件が違うと止まる。Claude の workflow は出力先 (`env` の `OUTPUT`) がこのフォルダの `claudeHaiku/`・`claudeOpus/` のため、新しいフォルダで作る時は `OUTPUT` を新しいフォルダに変え、`claude-request.json` を変える commit と一緒に push する (workflow は `claude-request.json` を変えた push でだけ動く)

1. 問いを作る。どのモデルも品質チェックの macOS アプリの `--corpus` で、配るビルドと同じ `FoundationModelsQuizEngine.makeQuestions` を通して作る。本文の区切りは `--corpus-character-limit 2048` (bannzai-mbp-3 の端末内のモデルの量 4096 の半分) でそろえる
   - 端末内・PCC・OpenAI・Gemini: bannzai-mbp-3 で `--corpus-model <onDevice|privateCloudCompute|openAI|gemini> --corpus-reading-limit 87 --corpus-character-limit 2048`。OpenAI と Gemini は `OPENAI_API_KEY`・`GEMINI_API_KEY` の環境変数で呼ぶ。PCC は開発用の署名 (`QUALITY_CHECK_SIGNING=Development`) が要り、上限 (終了コード 3) で止まったら翌日に同じ引数で続ける
   - Claude Haiku と Opus: `claude-request.json` (作るコードの commit・読書の数・本文の区切り) を変えて push すると、`.github/workflows/quality-check-corpus-claude.yml` が Workload Identity Federation のアクセストークンで作り、artifact に置く。artifact を `claudeHaiku/`・`claudeOpus/` に置いて commit する
2. `python3 QualityCheckReviews/model-comparison/sample.py QualityCheckReviews/model-comparison 244` で、6 つのモデルの全部が作り終えた読書から問いを選び、作り手を伏せた `review/batch-*.jsonl` と `review/key.jsonl` を書く
3. batch ごとに、6 つのモデルのどれでもない読み手が `../reviewer-prompt.md` に従って読み、`review/labels-*.jsonl` に書く
4. 同じ入力の問い (`review/batch-*.jsonl` で `id` のほかが同じ行) に違う判定が付いた組と、判定の誤りを指摘された問いは、組の代表 1 問ずつを `review/reread-input.jsonl` に集め、別の読み手が同じ `../reviewer-prompt.md` で `review/reread-labels.jsonl` に読み直し、その判定を組の全員の `labels-*.jsonl` の行に写す (2026-12-20 の測定では 13 組と 4 問を読み直した。同じ問いを 2 回読み直した時は後の判定を使う)
5. `python3 QualityCheckReviews/model-comparison/aggregate.py QualityCheckReviews/model-comparison > QualityCheckReviews/model-comparison/aggregate.md` で表を書く。新しいフォルダで測る時は、入力と出力先の両方をそのフォルダにする (`python3 QualityCheckReviews/model-comparison/aggregate.py <新しいフォルダ> > <新しいフォルダ>/aggregate.md`。出力先をこのフォルダのままにすると、今の `aggregate.md` を上書きする)
