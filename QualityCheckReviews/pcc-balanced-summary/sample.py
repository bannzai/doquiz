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
attempts_by_group = {
    "pr194": [attempt for attempt in review.read_jsonl(Path(sys.argv[1])) if attempt["questionPromptCandidate"] == "answerableQuestion"],
    "balanced": [attempt for attempt in review.read_jsonl(Path(sys.argv[2])) if attempt["questionPromptCandidate"] == "balancedSummaryAnswer"],
}
selected = [
    (group_name, attempt)
    for group_name, attempts in attempts_by_group.items()
    for attempt in attempts
    if attempt["questionKind"] == "summaryTrueFalse" and attempt["status"] == "accepted"
]
selected.sort(
    key=lambda group_and_attempt: hashlib.sha256(
        "\n".join([seed, group_and_attempt[0], group_and_attempt[1]["readingID"], str(group_and_attempt[1]["questionPlanIndex"])]).encode()
    ).hexdigest()
)
output.mkdir(parents=True, exist_ok=True)
question_ids = ["q%03d" % (index + 1) for index in range(len(selected))]
review.write_jsonl(
    output / "key.jsonl",
    [
        {
            "id": question_id,
            "group": group_name,
            "readingID": attempt["readingID"],
            "questionPromptCandidate": attempt["questionPromptCandidate"],
            "questionPlanIndex": attempt["questionPlanIndex"],
            "modelAnswer": attempt["modelAnswer"],
        }
        for question_id, (group_name, attempt) in zip(question_ids, selected)
    ],
)
# 1 人の読み手が 1 回で読み切れる数 (PR 194 の読みで 1 batch 約 37 問を読めた) に合わせるため。
batch_count = 6
batch_size = -(-len(selected) // batch_count)
for batch_index in range(batch_count):
    review.write_jsonl(
        output / ("batch-%02d.jsonl" % (batch_index + 1)),
        [
            review.blinded_question(question_id, attempt)
            for question_id, (_, attempt) in list(zip(question_ids, selected))[batch_index * batch_size : (batch_index + 1) * batch_size]
        ],
    )
print(
    json.dumps({group_name: sum(1 for selected_group_name, _ in selected if selected_group_name == group_name) for group_name in attempts_by_group}),
    len(selected),
    batch_size,
)
