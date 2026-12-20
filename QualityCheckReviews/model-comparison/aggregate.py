"""model-comparison の 6 つのモデルの問いごとの結果 (`<モデル>/corpus-attempts.jsonl`) と、作り手を伏せて読んだ結果 (`review/labels-*.jsonl`) から、
モデルごとの表 (悪い問いの割合の全体と種類ごと・利用者に出る問いが残る割合・1 問あたりの時間・1 問あたりの費用) を Markdown で標準出力に書く
(issue https://github.com/bannzai/doquiz/issues/244 )。
引数: <model-comparison のフォルダ>
冪等: 同じ入力なら同じ表を書く。"""
import collections, importlib.util, json, sys
from fractions import Fraction
from pathlib import Path

spec = importlib.util.spec_from_file_location("sample", Path(__file__).with_name("sample.py"))
sample = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sample)
review = sample.review

# 表の列に並べる問いの種類 (`QuestionKind` の rawValue)。並びは表の列の順
KINDS = ["comprehension", "fillInTheBlank", "written", "summaryTrueFalse"]
# 100 万トークンあたりのドル (入力, 出力)。値と出典は Doquiz/Quiz/QuizLanguageModel.swift のモデルの名前の隣のコメント
# (Claude は https://platform.claude.com/docs/en/about-claude/pricing を 2026-12-14 に、OpenAI と Gemini は poppo のセッションが 2026-11-20・21 に読んだ値)。
# 端末内のモデルと PCC は従量課金でないため 0
PRICES_USD_PER_MILLION_TOKENS = {
    "onDevice": (0, 0),
    "privateCloudCompute": (0, 0),
    "claudeHaiku": (Fraction("0.10"), Fraction("0.50")),
    "claudeOpus": (Fraction(4), Fraction(20)),
    "openAI": (Fraction("0.10"), Fraction("0.50")),
    "gemini": (Fraction("0.30"), Fraction("2.50")),
}

# FoundationModels の安全の検査 (guardrailViolation) で問いを作れなかった時の errorDescription。端末内のモデルと PCC の corpus-attempts.jsonl に出た文の全部
# (2026-12-20 の測定。外部の API のモデルには出ていない)
SAFETY_ERROR_DESCRIPTIONS = (
    "Response may contain sensitive or unsafe content",
    "Streamed response may contain sensitive or unsafe content",
    "May contain unsafe content",
    "Safety guardrail was triggered.",
)


def is_safety_failure(attempt):
    """attempt (corpus-attempts.jsonl の 1 行) が、モデルの安全の検査で問いを作れなかった結果なら True を返す。"""
    return attempt.get("errorDescription") in SAFETY_ERROR_DESCRIPTIONS


def percent(numerator, denominator):
    """numerator / denominator を小数 1 桁の百分率の文字列で返す。denominator が 0 の時は「-」。"""
    return "-" if denominator == 0 else "%.1f%%" % (100 * numerator / denominator)


def main():
    """sys.argv[1] の model-comparison のフォルダを読み、表と種類ごとの読んだ数を標準出力に書く。labels に抜け・重複があれば AssertionError で止まる。"""
    folder = Path(sys.argv[1])
    attempts_by_model = {model: review.read_jsonl(folder / model / "corpus-attempts.jsonl") for model in sample.MODELS}
    readings = sample.compared_readings(attempts_by_model)
    key = {row["id"]: row for row in review.read_jsonl(folder / "review" / "key.jsonl")}
    labels = {}
    for batch_path in sorted((folder / "review").glob("batch-*.jsonl")):
        rows = review.read_jsonl(batch_path.with_name(batch_path.name.replace("batch-", "labels-")))
        # 読み手が batch の全部の問いに 1 回ずつ付けたことを確かめる (抜け・重複のある結果で表を作らない)
        assert [row["id"] for row in rows] == [question["id"] for question in review.read_jsonl(batch_path)], batch_path
        for row in rows:
            assert row["verdict"] in ("good", "bad"), row
            labels[row["id"]] = row
    assert set(labels) == set(key)
    read_counts = collections.defaultdict(collections.Counter)
    bad_counts = collections.defaultdict(collections.Counter)
    categories = collections.defaultdict(collections.Counter)
    for question_id, label in labels.items():
        model, kind = key[question_id]["model"], key[question_id]["questionKind"]
        read_counts[model][kind] += 1
        if label["verdict"] == "bad":
            bad_counts[model][kind] += 1
            categories[model][label["categories"][0] if label["categories"] else "none"] += 1
    print("比べた読書: %d 回 (6 つのモデルの全部が作り終えた読書)\n" % len(readings))
    print(
        "| モデル | 読んだ問い | 悪い問いの割合 (重み付け) | 四択 | 穴埋め | 記述 | 要約の正誤 | 利用者に出る問いが残る割合 | 安全の検査で失敗 | 1 問あたりの時間 | 1 問あたりの費用 |"
    )
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for model in sample.MODELS:
        attempts = [attempt for attempt in attempts_by_model[model] if attempt["readingID"] in readings]
        shown = collections.Counter(attempt["questionKind"] for attempt in attempts if attempt["status"] == "accepted")
        # 種類ごとの悪い割合を、利用者に出る問いの種類ごとの数で重み付けする (issue 186 の pcc-mixed/aggregate.py と同じ)。読んでいない種類は重みから外す
        weighted_kinds = [kind for kind in KINDS if read_counts[model][kind] > 0]
        token_attempts = [attempt for attempt in attempts if attempt.get("inputTokenCount") is not None]
        input_price, output_price = PRICES_USD_PER_MILLION_TOKENS[model]
        cost = sum(Fraction(attempt["inputTokenCount"]) * input_price + Fraction(attempt["outputTokenCount"]) * output_price for attempt in token_attempts) / 1_000_000
        print(
            "| %s | %d | %s | %s | %s | %s | %s | %s (%d/%d) | %d | %.1f 秒 | %s |"
            % (
                model,
                sum(read_counts[model].values()),
                "%.1f%%"
                % (
                    100
                    * float(
                        sum(Fraction(bad_counts[model][kind], read_counts[model][kind]) * shown[kind] for kind in weighted_kinds)
                        / max(1, sum(shown[kind] for kind in weighted_kinds))
                    )
                ),
                *(percent(bad_counts[model][kind], read_counts[model][kind]) for kind in KINDS),
                percent(sum(shown.values()), len(attempts)),
                sum(shown.values()),
                len(attempts),
                sum(1 for attempt in attempts if is_safety_failure(attempt)),
                sum(attempt["seconds"] for attempt in attempts) / max(1, len(attempts)),
                "0 円 (従量課金でない)"
                if input_price == 0
                else "$%.5f (トークンの数のある %d/%d 問の平均。合計 $%.2f)" % (float(cost) / max(1, len(token_attempts)), len(token_attempts), len(attempts), float(cost)),
            )
        )
    # Claude の SDK (ClaudeForFoundationModels 0.2.3) は prompt cache を有効にし、入力のトークンの数に通常の入力・キャッシュの作成・キャッシュの読み込みを合わせて返す
    # (EventTranslator.swift の TurnUsage(usage:))。corpus-attempts.jsonl は区分ごとの数を持たないため、区分ごとの料金では求められない
    print(
        "\n1 問あたりの費用は、入力のトークンの数を通常の入力の単価で、出力のトークンの数を出力の単価で換算した値。"
        "Claude の入力の数はキャッシュの作成と読み込みを含む合計で、キャッシュの作成と読み込みの料金の区分は考えていない"
    )
    print("\n種類ごとの列は「悪い問い / 読んだ問い」。読んだ数と悪い数:\n")
    for model in sample.MODELS:
        print(
            "- %s: %s / 主な類型 %s"
            % (
                model,
                ", ".join("%s %d/%d" % (kind, bad_counts[model][kind], read_counts[model][kind]) for kind in KINDS),
                json.dumps(dict(categories[model].most_common()), ensure_ascii=False),
            )
        )


if __name__ == "__main__":
    main()
