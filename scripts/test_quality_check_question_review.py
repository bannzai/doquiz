"""scripts/quality-check-question-review.py の、問いの選び方・伏せ方・付けた結果の確かめ方・数え方のテスト。"""

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path

_spec = importlib.util.spec_from_file_location("question_review", Path(__file__).with_name("quality-check-question-review.py"))
question_review = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(question_review)


def attempt(reading_id, kind, status="accepted", index=0, candidate="original", previous_text=""):
    """`corpus-attempts.jsonl` の 1 行と同じ形の値を返す。"""
    return {
        "readingID": reading_id,
        "questionPromptCandidate": candidate,
        "questionPlanIndex": index,
        "questionKind": kind,
        "status": status,
        "questionText": "問い " + reading_id,
        "choices": ["甲", "乙"],
        "modelAnswer": "甲",
        "evidenceQuote": "引用",
        "rejectionReason": None,
        "errorDescription": None,
        "currentReadingText": "本文",
        "previousReadingText": previous_text,
        "seconds": 1.0,
    }


class SampleTests(unittest.TestCase):
    """利用者に出る問いだけから、種類ごとに決まった数を、seed で決まる順に選ぶことを確かめる。"""

    def test_利用者に出る問いだけを種類ごとに上限まで選ぶ(self):
        attempts = [attempt("a#%d" % index, "written") for index in range(5)] + [
            attempt("b#0", "comprehension"),
            attempt("c#0", "comprehension", status="rejected"),
            attempt("d#0", "comprehension", status="failed"),
        ]
        selected = question_review.sampled_attempts(attempts, "seed", per_kind=3)
        self.assertEqual([item["questionKind"] for item in selected], ["comprehension", "written", "written", "written"])
        self.assertEqual(selected[0]["readingID"], "b#0")

    def test_同じseedなら同じ問いを選び違うseedなら順が変わる(self):
        attempts = [attempt("a#%d" % index, "written") for index in range(30)]
        first = question_review.sampled_attempts(attempts, "seed", per_kind=10)
        self.assertEqual(first, question_review.sampled_attempts(attempts, "seed", per_kind=10))
        self.assertNotEqual(first, question_review.sampled_attempts(attempts, "other", per_kind=10))

    def test_読む人に渡す問いは候補と読書を伏せ前の本文を近い側だけにする(self):
        blinded = question_review.blinded_question("q001", attempt("a#1", "written", candidate="readableQuestion", previous_text="古" * 1500 + "近" * 1000))
        self.assertNotIn("questionPromptCandidate", blinded)
        self.assertNotIn("readingID", blinded)
        self.assertNotIn("readableQuestion", json.dumps(blinded, ensure_ascii=False))
        self.assertEqual(blinded["previousReadingTextTail"], "近" * 1000)
        self.assertEqual(blinded["previousReadingTextOmittedCharacterCount"], 1500)

    def test_前の本文が上限以下の時は全部を見せる(self):
        blinded = question_review.blinded_question("q001", attempt("a#1", "written", previous_text="前" * 1000))
        self.assertEqual(blinded["previousReadingTextTail"], "前" * 1000)
        self.assertEqual(blinded["previousReadingTextOmittedCharacterCount"], 0)

    def test_batchに分けて書き鍵で引ける(self):
        with tempfile.TemporaryDirectory() as directory:
            attempts_path = Path(directory) / "attempts.jsonl"
            question_review.write_jsonl(attempts_path, [attempt("a#%d" % index, kind) for index in range(3) for kind in question_review.QUESTION_KINDS])
            question_review.sample(attempts_path, Path(directory) / "review", "seed", per_kind=2, batch_size=3)
            batches = sorted((Path(directory) / "review").glob("batch-*.jsonl"))
            self.assertEqual([path.name for path in batches], ["batch-01.jsonl", "batch-02.jsonl", "batch-03.jsonl"])
            questions = [question for path in batches for question in question_review.read_jsonl(path)]
            keys = question_review.read_jsonl(Path(directory) / "review" / "key.jsonl")
            self.assertEqual([question["id"] for question in questions], [key["id"] for key in keys])
            self.assertEqual(len(questions), 8)
            self.assertEqual(sorted({question["questionKind"] for question in questions}), sorted(question_review.QUESTION_KINDS))


class ValidatedLabelsTests(unittest.TestCase):
    """付けた結果が、選んだ問いに 1 つずつ、定義どおりの値で付いている時だけ通ることを確かめる。"""

    def test_定義どおりの結果は通る(self):
        labels = [{"id": "q001", "verdict": "good", "categories": []}, {"id": "q002", "verdict": "bad", "categories": ["copiedText", "other"], "note": "写し"}]
        self.assertEqual(sorted(question_review.validated_labels(labels, ["q001", "q002"])), ["q001", "q002"])

    def test_定義と違う結果は止める(self):
        for name, labels in {
            "付け忘れ": [{"id": "q001", "verdict": "good", "categories": []}],
            "2回付けた": [{"id": "q001", "verdict": "good", "categories": []}] * 2 + [{"id": "q002", "verdict": "good", "categories": []}],
            "定義に無い類型": [{"id": "q001", "verdict": "bad", "categories": ["copied"]}, {"id": "q002", "verdict": "good", "categories": []}],
            "悪いのに類型が無い": [{"id": "q001", "verdict": "bad", "categories": []}, {"id": "q002", "verdict": "good", "categories": []}],
            "良いのに類型がある": [{"id": "q001", "verdict": "good", "categories": ["other"]}, {"id": "q002", "verdict": "good", "categories": []}],
            "良し悪しの書き間違い": [{"id": "q001", "verdict": "ok", "categories": []}, {"id": "q002", "verdict": "good", "categories": []}],
            "選んでいない問い": [{"id": "q001", "verdict": "good", "categories": []}, {"id": "q002", "verdict": "good", "categories": []}, {"id": "q999", "verdict": "good", "categories": []}],
        }.items():
            with self.subTest(name), self.assertRaises(ValueError):
                question_review.validated_labels(labels, ["q001", "q002"])


class SummaryTests(unittest.TestCase):
    """種類ごとの割合と、利用者に出る問いの数で重み付けした全体の割合を数えることを確かめる。"""

    def test_全体の割合は利用者に出る問いの数で重み付けする(self):
        # 利用者に出る問いは written が 3 問・comprehension が 1 問。読んだのは各 1 問で、written だけが悪い
        attempts = [attempt("w#%d" % index, "written") for index in range(3)] + [attempt("c#0", "comprehension"), attempt("c#1", "comprehension", status="rejected")]
        keys = [
            {"id": "q001", "readingID": "w#0", "questionPromptCandidate": "original", "questionPlanIndex": 0, "questionKind": "written"},
            {"id": "q002", "readingID": "c#0", "questionPromptCandidate": "original", "questionPlanIndex": 0, "questionKind": "comprehension"},
        ]
        labels = {"q001": {"id": "q001", "verdict": "bad", "categories": ["copiedText"]}, "q002": {"id": "q002", "verdict": "good", "categories": []}}
        text = question_review.summary_text(attempts, keys, labels)
        self.assertIn("| written | 3 | 3 | 1 | 1 | 100.0% |", text)
        self.assertIn("| comprehension | 2 | 1 | 1 | 0 | 0.0% |", text)
        self.assertIn("| fillInTheBlank | 0 | 0 | 0 | 0 | - |", text)
        # 重み付け: (1.0 × 3 + 0.0 × 1) / 4 = 75%。選んだ問いの単純な割合 (50%) にはしない
        self.assertIn("| 全部 (利用者に出る問いの数で重み付け) | 5 | 4 | 2 | 1 | 75.0% |", text)
        self.assertIn("| copiedText | 0 (0.0%) | 0 (-) | 0 (-) | 1 (100.0%) | 75.0% |", text)


if __name__ == "__main__":
    unittest.main()
