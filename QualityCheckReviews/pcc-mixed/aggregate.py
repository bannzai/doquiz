"""pcc-mixed の labels と key を側 (直す前・直した後) ごとに集計し、tmp/final/criterion.md の合格の条件で判定する。
引数: <attempts-with-before.jsonl> <pcc-mixed のフォルダ>"""
import collections, json, sys
from fractions import Fraction
from pathlib import Path

def read(p):
    """JSON Lines のファイル p を読み、空でない行ごとの dict の list を返す。"""
    return [json.loads(l) for l in Path(p).read_text().splitlines() if l.strip()]

attempts = read(sys.argv[1])
folder = Path(sys.argv[2])
kinds = ["comprehension", "fillInTheBlank", "written", "summaryTrueFalse"]
cands = collections.defaultdict(set)
for a in attempts:
    cands[a["readingID"]].add(a["questionPromptCandidate"])
readings = {r for r, c in cands.items() if {"readableQuestion", "answerableQuestion"} <= c}
shown = {"before": collections.Counter(), "after": collections.Counter()}
total = {"before": collections.Counter(), "after": collections.Counter()}
guard = {"before": collections.Counter(), "after": collections.Counter()}
for a in attempts:
    if a["readingID"] not in readings:
        continue
    side = "before" if a["questionPromptCandidate"] == "readableQuestion" else "after"
    total[side][a["questionKind"]] += 1
    if "sensitive or unsafe" in json.dumps(a, ensure_ascii=False):
        guard[side][a["questionKind"]] += 1
    if (a.get("beforeStatus") == "shown" if side == "before" else a["status"] == "accepted"):
        shown[side][a["questionKind"]] += 1
key = {k["id"]: k for k in read(folder / "key.jsonl")}
labels = {}
for i in range(1, 11):
    rows = read(folder / ("labels-%02d.jsonl" % i))
    assert [r["id"] for r in rows] == [b["id"] for b in read(folder / ("batch-%02d.jsonl" % i))], i
    for r in rows:
        assert r["verdict"] in ("good", "bad"), r
        labels[r["id"]] = r
assert set(labels) == set(key)
bad = {"before": collections.Counter(), "after": collections.Counter()}
read_n = {"before": collections.Counter(), "after": collections.Counter()}
cats = {"before": collections.Counter(), "after": collections.Counter()}
for i, r in labels.items():
    k = key[i]
    read_n[k["group"]][k["questionKind"]] += 1
    if r["verdict"] == "bad":
        bad[k["group"]][k["questionKind"]] += 1
        cats[k["group"]][r["categories"][0] if r["categories"] else "none"] += 1
result = {}
for side in ("before", "after"):
    w = sum(Fraction(bad[side][k], read_n[side][k]) * shown[side][k] for k in kinds) / sum(shown[side][k] for k in kinds)
    result[side] = w
    print(side, "readings", len(readings), "shown", dict(shown[side]), "sum", sum(shown[side].values()))
    print("  attempts", dict(total[side]), "guardrail", dict(guard[side]))
    for k in kinds:
        print("  %-17s %3d/%3d = %.1f%%" % (k, bad[side][k], read_n[side][k], 100 * bad[side][k] / read_n[side][k]))
    print("  weighted %.2f%%  raw %d/%d" % (100 * float(w), sum(bad[side].values()), sum(read_n[side].values())))
    print("  categories(primary)", dict(cats[side].most_common()))
c1 = result["after"] < result["before"]
c2 = {k: Fraction(bad["after"][k], read_n["after"][k]) <= Fraction(bad["before"][k], read_n["before"][k]) for k in kinds}
c3 = sum(shown["after"].values()) >= Fraction(8, 10) * sum(shown["before"].values())
print("pass1", c1, "pass2", c2, "pass3", c3, "PASS" if c1 and all(c2.values()) and c3 else "FAIL")
