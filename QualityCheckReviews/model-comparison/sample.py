"""6 つのモデルが同じ本文から作った問い (`<モデル>/corpus-attempts.jsonl`) から、6 つのモデルの全部が作り終えた読書の問いだけを使い、
quality-check-question-review.py の sample と同じ選び方 (利用者に出る問いから種類ごとに無作為) でモデルごとに選び、
混ぜて作り手を伏せた batch と、問いの ID から作り手を引く key を書く (issue https://github.com/bannzai/doquiz/issues/244 )。
引数: <model-comparison のフォルダ> <seed>
冪等: 同じ入力と seed なら同じ batch と key を書く (上書き)。読んだ結果 (labels-*.jsonl) がある時は、key と batch が変わる選び直しを止める。"""
import hashlib, importlib.util, json, sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("review", Path(__file__).resolve().parents[2] / "scripts" / "quality-check-question-review.py")
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)

# 比べる 6 つのモデル (`QuizGenerationModel` の生の値。結果のフォルダの名前)
MODELS = ["onDevice", "privateCloudCompute", "claudeHaiku", "claudeOpus", "openAI", "gemini"]
# 読む数は issue 186 (PR 194) の pcc-mixed/sample.py と同じ (四択・記述 85、要約の正誤 170、穴埋めは 100 まで。足りない種類は全部)
KIND_COUNTS = {"comprehension": 85, "written": 85, "summaryTrueFalse": 170, "fillInTheBlank": 100}
# 1 つの batch の問いの数。issue 186 で 1 人の読み手が読んだ数 (747 問を 10 人) と同じ程度にする
BATCH_SIZE = 75


def compared_readings(attempts_by_model):
    """6 つのモデルの全部に結果のある読書の ID の集合を返す (どれかのモデルが作り終えていない読書は比べに入れない)。"""
    return set.intersection(*({attempt["readingID"] for attempt in attempts} for attempts in attempts_by_model.values()))


def main():
    folder = Path(sys.argv[1])
    seed = sys.argv[2]
    attempts_by_model = {model: review.read_jsonl(folder / model / "corpus-attempts.jsonl") for model in MODELS}
    readings = compared_readings(attempts_by_model)
    selected = [
        (model, attempt)
        for model, attempts in attempts_by_model.items()
        for attempt in review.sampled_attempts([a for a in attempts if a["readingID"] in readings], seed, 0, KIND_COUNTS)
    ]
    # 作り手が並びから分からないように、作り手の名前を含めた文字列の SHA-256 の順に混ぜる
    selected.sort(
        key=lambda pair: hashlib.sha256("\n".join([seed, "order", pair[0], pair[1]["readingID"], str(pair[1]["questionPlanIndex"])]).encode()).hexdigest()
    )
    review_folder = folder / "review"
    review_folder.mkdir(parents=True, exist_ok=True)
    ids = ["q%04d" % (index + 1) for index in range(len(selected))]
    keys = [
        {"id": question_id, "model": model, "readingID": attempt["readingID"], "questionPlanIndex": attempt["questionPlanIndex"], "questionKind": attempt["questionKind"]}
        for question_id, (model, attempt) in zip(ids, selected)
    ]
    pairs = list(zip(ids, selected))
    batches = {
        "batch-%02d.jsonl" % (batch_index + 1): [
            review.blinded_question(question_id, attempt) for question_id, (_, attempt) in pairs[batch_index * BATCH_SIZE : (batch_index + 1) * BATCH_SIZE]
        ]
        for batch_index in range(-(-len(selected) // BATCH_SIZE))
    }
    # 読んだ結果は問いの ID で key に結び付くため、選び直して ID の指す問いや batch の分け方が変わると、前の問いに付けた結果を別のモデルの問いの結果として数えてしまう
    if any(review_folder.glob("labels-*.jsonl")) and (
        not (review_folder / "key.jsonl").exists()
        or review.read_jsonl(review_folder / "key.jsonl") != keys
        or {path.name: review.read_jsonl(path) for path in review_folder.glob("batch-*.jsonl")} != batches
    ):
        raise SystemExit("読んだ結果 (labels-*.jsonl) がある出力先で、問いの ID が指す問いか batch の分け方を変えて選び直そうとした: " + str(review_folder))
    # 選び直しで batch の数が減った時、前の batch が残ると、key に無い問いを読み手に渡してしまう
    for stale_batch in review_folder.glob("batch-*.jsonl"):
        if stale_batch.name not in batches:
            stale_batch.unlink()
    review.write_jsonl(review_folder / "key.jsonl", keys)
    for batch_name, batch_questions in batches.items():
        review.write_jsonl(review_folder / batch_name, batch_questions)
    print(
        json.dumps(
            {
                "readings": len(readings),
                "selected": {model: {kind: sum(1 for m, a in selected if m == model and a["questionKind"] == kind) for kind in KIND_COUNTS} for model in MODELS},
                "batches": len(batches),
            },
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
