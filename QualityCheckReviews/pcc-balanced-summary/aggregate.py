"""pcc-balanced-summary の labels と key を版 (PR 194・この PR) ごとに数え、PR 245 の本文の「比べ方と合格の線」の 4 つの線で判定する。
数える問い (corpus の balancedSummaryAnswer の受け入れた要約の正誤) と、読み手が読んだこの PR の問い (key の balanced) が同じでない時は判定せずに落ちる。
引数: <この PR の corpus-attempts.jsonl> <pcc-balanced-summary のフォルダ>"""
import collections, json, sys
from pathlib import Path


def read_json_lines(path):
    """JSON Lines のファイル path を読み、空でない行ごとの dict の list を返す。"""
    return [json.loads(line) for line in Path(path).read_text().splitlines() if line.strip()]


def bad_rate(group_name):
    """版 (と答え) の組 group_name のうち、読み手が悪い問いとした割合を返す。"""
    return bad_count_by_group[group_name] / question_count_by_group[group_name]


folder = Path(sys.argv[2])
shown_attempts = [
    attempt
    for attempt in read_json_lines(sys.argv[1])
    if attempt["questionPromptCandidate"] == "balancedSummaryAnswer"
    and attempt["questionKind"] == "summaryTrueFalse"
    and attempt["status"] == "accepted"
]
key_entry_by_question_id = {key_entry["id"]: key_entry for key_entry in read_json_lines(folder / "key.jsonl")}
assert sorted((attempt["readingID"], attempt["questionPlanIndex"], attempt["modelAnswer"]) for attempt in shown_attempts) == sorted(
    (key_entry["readingID"], key_entry["questionPlanIndex"], key_entry["modelAnswer"])
    for key_entry in key_entry_by_question_id.values()
    if key_entry["group"] == "balanced"
), "数えた問いと読み手が読んだ問いが違う"
label_by_question_id = {}
for batch_path in sorted(folder.glob("batch-*.jsonl")):
    labels = read_json_lines(folder / batch_path.name.replace("batch-", "labels-"))
    assert [label["id"] for label in labels] == [batch_question["id"] for batch_question in read_json_lines(batch_path)], batch_path
    for label in labels:
        assert label["verdict"] in ("good", "bad"), label
        label_by_question_id[label["id"]] = label
assert set(label_by_question_id) == set(key_entry_by_question_id)
question_count_by_group = collections.Counter()
bad_count_by_group = collections.Counter()
bad_category_counts_by_group = collections.defaultdict(collections.Counter)
for question_id, label in label_by_question_id.items():
    key_entry = key_entry_by_question_id[question_id]
    for group_name in (key_entry["group"], key_entry["group"] + ":" + key_entry["modelAnswer"]):
        question_count_by_group[group_name] += 1
        if label["verdict"] == "bad":
            bad_count_by_group[group_name] += 1
            bad_category_counts_by_group[group_name][label["categories"][0]] += 1
for group_name in sorted(question_count_by_group):
    print(
        "%-20s %3d/%3d = %5.1f%%  %s"
        % (
            group_name,
            bad_count_by_group[group_name],
            question_count_by_group[group_name],
            100 * bad_count_by_group[group_name] / question_count_by_group[group_name],
            dict(bad_category_counts_by_group[group_name].most_common()),
        )
    )
contradicting_count = sum(1 for attempt in shown_attempts if attempt["modelAnswer"] == "誤り")
contradicting_share_passed = 0.3 <= contradicting_count / len(shown_attempts) <= 0.7
bad_rate_vs_pr194_passed = bad_rate("balanced") <= bad_rate("pr194") + 0.10
contradicting_bad_rate_passed = bad_rate("balanced:誤り") <= 0.30
shown_count_passed = len(shown_attempts) >= 74
print("shown", len(shown_attempts), "contradicting", contradicting_count, "share %.1f%%" % (100 * contradicting_count / len(shown_attempts)))
print("line1", contradicting_share_passed, "line2", bad_rate_vs_pr194_passed, "line3", contradicting_bad_rate_passed, "line4", shown_count_passed, "PASS" if contradicting_share_passed and bad_rate_vs_pr194_passed and contradicting_bad_rate_passed and shown_count_passed else "FAIL")
