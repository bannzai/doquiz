# 6 つのモデルを同じ本文で比べた問い

同じ本文 (`QualityCheckCorpus/` の先頭 87 回の読書) から、6 つのモデル (端末内・PCC・Claude Haiku・Claude Opus・OpenAI・Gemini) で今の頼み方の問いを作り、
作り手を伏せて読んだ結果 (issue https://github.com/bannzai/doquiz/issues/244 )。数え方と読む数は issue 186 (`../pcc-mixed`) と同じ。

## 2026-12-20 の測定

- 比べた読書は 55 回。PCC は bannzai-mbp-3 で 24 読書、作業用の Mac で続きの 31 読書を作った所で、2 台とも PCC の利用の上限 (`Usage quota reached`) に当たった。上限は翌日まで戻らず、6 つのモデルの全部に結果のある 55 読書で比べた (ほかの 5 つのモデルの 87 読書分の問いも各フォルダに残している)
- 読み手は Claude Sonnet 5.5 (6 つのモデルのどれでもない)。batch 1 つに 1 つの読み手を当てた
- 読んだ数は issue 186 と同じ上限 (四択・記述 85、要約の正誤 170、穴埋め 100) で、利用者に出る問いがそれより少ない種類は全部を読んだ。結果は `aggregate.md`

## もう一度測る手順

1. 問いを作る。どのモデルも品質チェックの macOS アプリの `--corpus` で、配るビルドと同じ `FoundationModelsQuizEngine.makeQuestions` を通して作る。本文の区切りは `--corpus-character-limit 2048` (bannzai-mbp-3 の端末内のモデルの量 4096 の半分) でそろえる
   - 端末内・PCC・OpenAI・Gemini: bannzai-mbp-3 で `--corpus-model <onDevice|privateCloudCompute|openAI|gemini> --corpus-reading-limit 87 --corpus-character-limit 2048`。OpenAI と Gemini は `OPENAI_API_KEY`・`GEMINI_API_KEY` の環境変数で呼ぶ。PCC は開発用の署名 (`QUALITY_CHECK_SIGNING=Development`) が要り、上限 (終了コード 3) で止まったら翌日に同じ引数で続ける
   - Claude Haiku と Opus: `claude-request.json` (作るコードの commit・読書の数・本文の区切り) を変えて push すると、`.github/workflows/quality-check-corpus-claude.yml` が Workload Identity Federation のアクセストークンで作り、artifact に置く。artifact を `claudeHaiku/`・`claudeOpus/` に置いて commit する
2. `python3 QualityCheckReviews/model-comparison/sample.py QualityCheckReviews/model-comparison 244` で、6 つのモデルの全部が作り終えた読書から問いを選び、作り手を伏せた `review/batch-*.jsonl` と `review/key.jsonl` を書く
3. batch ごとに、6 つのモデルのどれでもない読み手が `../reviewer-prompt.md` に従って読み、`review/labels-*.jsonl` に書く
4. `python3 QualityCheckReviews/model-comparison/aggregate.py QualityCheckReviews/model-comparison > QualityCheckReviews/model-comparison/aggregate.md` で表を書く
