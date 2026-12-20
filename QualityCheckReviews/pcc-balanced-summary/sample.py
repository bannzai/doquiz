"""PR 194 の直した後 (answerableQuestion) の利用者に出た要約の正誤と、この PR (balancedSummaryAnswer) の利用者に出た要約の正誤の
全部を混ぜ、seed で決まる順に並べて、版を伏せた batch と、版を引く key を書く。
引数: <PR 194 の corpus-attempts.jsonl> <この PR の corpus-attempts.jsonl> <出力のフォルダ> <seed>"""
import hashlib, importlib.util, json, sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("review", "scripts/quality-check-question-review.py")
review = importlib.util.module_from_spec(spec)
spec.loader.exec_module(review)

output = Path(sys.argv[3])
seed = sys.argv[4]
sides = {
    "pr194": [a for a in review.read_jsonl(Path(sys.argv[1])) if a["questionPromptCandidate"] == "answerableQuestion"],
    "balanced": [a for a in review.read_jsonl(Path(sys.argv[2])) if a["questionPromptCandidate"] == "balancedSummaryAnswer"],
}
selected = [(group, a) for group, rows in sides.items() for a in rows if a["questionKind"] == "summaryTrueFalse" and a["status"] == "accepted"]
selected.sort(key=lambda pair: hashlib.sha256("\n".join([seed, pair[0], pair[1]["readingID"], str(pair[1]["questionPlanIndex"])]).encode()).hexdigest())
output.mkdir(parents=True, exist_ok=True)
ids = ["q%03d" % (i + 1) for i in range(len(selected))]
review.write_jsonl(output / "key.jsonl", [{"id": i, "group": g, "readingID": a["readingID"], "questionPromptCandidate": a["questionPromptCandidate"], "questionPlanIndex": a["questionPlanIndex"], "modelAnswer": a["modelAnswer"]} for i, (g, a) in zip(ids, selected)])
# 1 人の読み手が 1 回で読み切れる数 (PR 194 の読みで 1 batch 約 37 問を読めた) に合わせるため。
batch_count = 6
size = -(-len(selected) // batch_count)
for b in range(batch_count):
    review.write_jsonl(output / ("batch-%02d.jsonl" % (b + 1)), [review.blinded_question(i, a) for i, (_, a) in list(zip(ids, selected))[b * size:(b + 1) * size]])
print(json.dumps({g: sum(1 for gg, _ in selected if gg == g) for g in sides}), len(selected), size)
