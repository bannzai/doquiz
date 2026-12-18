"""直す前 (readableQuestion を 17cb903 の検査で見直して通った問い) と直した後 (answerableQuestion の accepted) を、
quality-check-question-review.py の sample と同じ選び方で側ごとに選び、混ぜて 1 組の batch と key を書く。
引数: <attempts-with-before.jsonl> <出力のフォルダ> <seed>"""
import hashlib, importlib.util, json, sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("review", "scripts/quality-check-question-review.py")
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)

attempts = review.read_jsonl(Path(sys.argv[1]))
output = Path(sys.argv[2])
seed = sys.argv[3]
# 読む数は tmp/final/criterion.md の「読む数」(四択・記述 85、要約の正誤 170、穴埋めは 100 まで。足りない種類は全部)
kind_counts = {"comprehension": 85, "written": 85, "summaryTrueFalse": 170, "fillInTheBlank": 100}
sides = {
    "before": [{**a, "status": "accepted" if a["beforeStatus"] == "shown" else "notShown"} for a in attempts if a["questionPromptCandidate"] == "readableQuestion"],
    "after": [a for a in attempts if a["questionPromptCandidate"] == "answerableQuestion"],
}
selected = [(group, a) for group, rows in sides.items() for a in review.sampled_attempts(rows, seed, 0, kind_counts)]
selected.sort(key=lambda pair: hashlib.sha256("\n".join([seed, "order", pair[1]["readingID"], pair[1]["questionPromptCandidate"], str(pair[1]["questionPlanIndex"])]).encode()).hexdigest())
output.mkdir(parents=True, exist_ok=True)
ids = ["q%03d" % (i + 1) for i in range(len(selected))]
review.write_jsonl(output / "key.jsonl", [{"id": i, "group": g, "readingID": a["readingID"], "questionPromptCandidate": a["questionPromptCandidate"], "questionPlanIndex": a["questionPlanIndex"], "questionKind": a["questionKind"]} for i, (g, a) in zip(ids, selected)])
batch_count = 10
size = -(-len(selected) // batch_count)
for b in range(batch_count):
    review.write_jsonl(output / ("batch-%02d.jsonl" % (b + 1)), [review.blinded_question(i, a) for i, (_, a) in list(zip(ids, selected))[b * size:(b + 1) * size]])
print(json.dumps({g: {k: sum(1 for gg, a in selected if gg == g and a["questionKind"] == k) for k in kind_counts} for g in sides}, ensure_ascii=False), len(selected), size)
