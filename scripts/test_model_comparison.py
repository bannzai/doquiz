"""QualityCheckReviews/model-comparison の sample.py (選び直しを止める検査) と aggregate.py (安全の検査で失敗した数・費用・重み付けの割合) のテスト。"""

import contextlib
import importlib.util
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

_spec = importlib.util.spec_from_file_location("aggregate", Path(__file__).resolve().parents[1] / "QualityCheckReviews" / "model-comparison" / "aggregate.py")
aggregate = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(aggregate)
sample = aggregate.sample


def attempt(reading_id, kind, index, status="accepted", error_description=None, reading_text="本文", input_tokens=1000, output_tokens=100):
    """`corpus-attempts.jsonl` の 1 行と同じ形の値を返す。"""
    return {
        "readingID": reading_id,
        "questionPromptCandidate": "original",
        "questionPlanIndex": index,
        "questionKind": kind,
        "status": status,
        "questionText": "問い %s %d" % (reading_id, index),
        "choices": [],
        "modelAnswer": "答え",
        "evidenceQuote": "引用",
        "errorDescription": error_description,
        "currentReadingText": reading_text,
        "previousReadingText": "",
        "seconds": 2.0,
        "inputTokenCount": input_tokens,
        "outputTokenCount": output_tokens,
    }


def write_jsonl(path, rows):
    """rows を JSON Lines で path に書く。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("".join(json.dumps(row, ensure_ascii=False) + "\n" for row in rows), encoding="utf-8")


def run_main(module, *arguments):
    """module.main を sys.argv に arguments を入れて呼び、標準出力の文字列を返す。"""
    output = io.StringIO()
    original_argv = sys.argv
    sys.argv = ["script", *arguments]
    try:
        with contextlib.redirect_stdout(output):
            module.main()
    finally:
        sys.argv = original_argv
    return output.getvalue()


def make_folder(directory, extra_attempts_by_model=None):
    """6 つのモデルが読書 r1 から四択 2 問を作った model-comparison のフォルダを directory に作る。extra_attempts_by_model の行をモデルごとに足す。"""
    for model in sample.MODELS:
        write_jsonl(
            directory / model / "corpus-attempts.jsonl",
            [attempt("r1", "comprehension", 0), attempt("r1", "comprehension", 1)] + (extra_attempts_by_model or {}).get(model, []),
        )


def write_labels(directory, verdict_by_model):
    """review/key.jsonl のモデルごとに verdict_by_model の判定を付けた labels-*.jsonl を、batch と同じ並びで書く。"""
    key = {row["id"]: row for row in sample.review.read_jsonl(directory / "review" / "key.jsonl")}
    for batch_path in (directory / "review").glob("batch-*.jsonl"):
        write_jsonl(
            batch_path.with_name(batch_path.name.replace("batch-", "labels-")),
            [
                {"id": question["id"], "verdict": verdict_by_model[key[question["id"]]["model"]], "categories": [], "note": ""}
                for question in sample.review.read_jsonl(batch_path)
            ],
        )


def table_row(output, model):
    """aggregate.py の出力の表から model の行のセルの一覧を返す。"""
    return [cell.strip() for cell in next(line for line in output.splitlines() if line.startswith("| %s |" % model)).strip("|").split(" | ")]


class SampleTests(unittest.TestCase):
    """sample.py が、読んだ結果 (labels-*.jsonl) のある出力先で key と batch を変える選び直しを止めることのテスト。"""

    def test_同じseedの選び直しは読んだ結果があっても同じkeyとbatchを書く(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            write_labels(directory, {model: "good" for model in sample.MODELS})
            before = {path.name: path.read_bytes() for path in (directory / "review").glob("*.jsonl")}
            run_main(sample, str(directory), "244")
            self.assertEqual({path.name: path.read_bytes() for path in (directory / "review").glob("*.jsonl")}, before)

    def test_読んだ結果がある時に別のseedで選び直すと止まりkeyとbatchを書き換えない(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            write_labels(directory, {model: "good" for model in sample.MODELS})
            before = {path.name: path.read_bytes() for path in (directory / "review").glob("*.jsonl")}
            with self.assertRaises(SystemExit):
                run_main(sample, str(directory), "245")
            self.assertEqual({path.name: path.read_bytes() for path in (directory / "review").glob("*.jsonl")}, before)

    def test_読んだ結果が無ければ別のseedで選び直せる(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            run_main(sample, str(directory), "245")
            self.assertEqual(len(sample.review.read_jsonl(directory / "review" / "key.jsonl")), 2 * len(sample.MODELS))

    def test_読んだ結果が無い選び直しでbatchの数が減ると前のbatchを消す(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            sample.review.write_jsonl(directory / "review" / "batch-99.jsonl", [])
            run_main(sample, str(directory), "244")
            self.assertEqual(sorted(path.name for path in (directory / "review").glob("batch-*.jsonl")), ["batch-01.jsonl"])


class AggregateTests(unittest.TestCase):
    """aggregate.py の表の安全の検査で失敗した数・費用・重み付けの割合と、読み手の結果の抜けで止まることのテスト。"""

    def test_安全の検査の4つの文を数え本文に同じ語がある問いと別の失敗は数えない(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(
                directory,
                {
                    "onDevice": [
                        attempt("r1", "written", 2 + index, status="failed", error_description=text)
                        for index, text in enumerate(aggregate.SAFETY_ERROR_DESCRIPTIONS)
                    ]
                    + [
                        # 本文に安全の検査の文と同じ語があっても、安全の検査の失敗ではない
                        attempt("r1", "written", 10, status="rejected", reading_text="Response may contain sensitive or unsafe content"),
                        attempt("r1", "written", 11, status="failed", error_description="Content contains 4097 tokens, which exceeds the maximum allowed context"),
                    ]
                },
            )
            run_main(sample, str(directory), "244")
            write_labels(directory, {model: "good" for model in sample.MODELS})
            output = run_main(aggregate, str(directory))
            self.assertEqual(table_row(output, "onDevice")[8], "4")
            self.assertEqual(table_row(output, "gemini")[8], "0")

    def test_費用はトークンの数に料金をかけ悪い割合は種類ごとの割合を出る問いの数で重み付けする(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            write_labels(directory, {model: ("bad" if model == "openAI" else "good") for model in sample.MODELS})
            output = run_main(aggregate, str(directory))
            # OpenAI は 100 万トークンあたり入力 $0.10・出力 $0.50。1 問は 1000 × 0.10 / 1e6 + 100 × 0.50 / 1e6 = $0.00015
            self.assertEqual(table_row(output, "openAI")[10], "$0.00015 (トークンの数のある 2/2 問の平均。合計 $0.00)")
            self.assertEqual(table_row(output, "openAI")[2], "100.0%")
            self.assertEqual(table_row(output, "claudeOpus")[2], "0.0%")
            self.assertEqual(table_row(output, "onDevice")[10], "0 円 (従量課金でない)")

    def test_読み手の結果に抜けがあると止まる(self):
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            make_folder(directory)
            run_main(sample, str(directory), "244")
            write_labels(directory, {model: "good" for model in sample.MODELS})
            labels_path = next((directory / "review").glob("labels-*.jsonl"))
            labels_path.write_text("".join(labels_path.read_text(encoding="utf-8").splitlines(keepends=True)[1:]), encoding="utf-8")
            with self.assertRaises(AssertionError):
                run_main(aggregate, str(directory))


if __name__ == "__main__":
    unittest.main()
