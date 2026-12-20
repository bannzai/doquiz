"""pcc-balanced-summary の labels と key を版 (PR 194・この PR) ごとに数え、PR 245 の本文の「比べ方と合格の線」の 4 つの線で判定する。
引数: <この PR の corpus-attempts.jsonl> <pcc-balanced-summary のフォルダ>"""
import collections, json, sys
from pathlib import Path


def read(p):
    """JSON Lines のファイル p を読み、空でない行ごとの dict の list を返す。"""
    return [json.loads(l) for l in Path(p).read_text().splitlines() if l.strip()]


folder = Path(sys.argv[2])
shown = [a for a in read(sys.argv[1]) if a["questionKind"] == "summaryTrueFalse" and a["status"] == "accepted"]
key = {k["id"]: k for k in read(folder / "key.jsonl")}
labels = {}
for batch in sorted(folder.glob("batch-*.jsonl")):
    rows = read(folder / batch.name.replace("batch-", "labels-"))
    assert [r["id"] for r in rows] == [b["id"] for b in read(batch)], batch
    for r in rows:
        assert r["verdict"] in ("good", "bad"), r
        labels[r["id"]] = r
assert set(labels) == set(key)
count = collections.Counter()
bad = collections.Counter()
cats = collections.defaultdict(collections.Counter)
for i, r in labels.items():
    k = key[i]
    for group in (k["group"], k["group"] + ":" + k["modelAnswer"]):
        count[group] += 1
        if r["verdict"] == "bad":
            bad[group] += 1
            cats[group][r["categories"][0]] += 1
for group in sorted(count):
    print("%-20s %3d/%3d = %5.1f%%  %s" % (group, bad[group], count[group], 100 * bad[group] / count[group], dict(cats[group].most_common())))
contradicting = sum(1 for a in shown if a["modelAnswer"] == "誤り")
rate = lambda g: bad[g] / count[g]
line1 = 0.3 <= contradicting / len(shown) <= 0.7
line2 = rate("balanced") <= rate("pr194") + 0.10
line3 = rate("balanced:誤り") <= 0.30
line4 = len(shown) >= 74
print("shown", len(shown), "contradicting", contradicting, "share %.1f%%" % (100 * contradicting / len(shown)))
print("line1", line1, "line2", line2, "line3", line3, "line4", line4, "PASS" if line1 and line2 and line3 and line4 else "FAIL")
