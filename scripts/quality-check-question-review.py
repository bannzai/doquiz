#!/usr/bin/env python3
"""品質チェックが本文から作った問い (`corpus-attempts.jsonl`) を、人か agent が読んで良し悪しを付けるために選び、付けた結果を数える。

使い方:
  python3 scripts/quality-check-question-review.py sample <corpus-attempts.jsonl> <出力のディレクトリ> --seed <文字列> [--per-kind 80] [--batch-size 40]
      利用者に出る問い (status が accepted) から、問いの種類ごとに --per-kind 問ずつ (足りない種類は全部) を、--seed で決まる順に選ぶ。
      出力のディレクトリに、読む人に渡す batch-NN.jsonl (どの指示の文の候補・どの読書が作ったかを伏せたもの) と、
      伏せた値を引く key.jsonl を書く。読む人は batch-NN.jsonl を読み、labels-NN.jsonl に 1 問 1 行で付ける
  python3 scripts/quality-check-question-review.py summarize <corpus-attempts.jsonl> <ディレクトリ>
      ディレクトリの key.jsonl と labels-*.jsonl から、問いの種類ごと・類型ごとの悪い問いの割合の表を Markdown で出す。
      全体の割合は、種類ごとの割合を、corpus-attempts.jsonl の利用者に出る問いの種類ごとの数で重み付けして求める
      (種類ごとに同じ数を選んでいるため、選んだ問いの単純な割合は利用者に出る問いの割合にならない)

類型の定義と付け方は documents/quality-check-macos.md の「問いを読んで良し悪しを付ける」が正。
言語モデルを呼ばない。同じ入力と --seed なら同じ出力になる (冪等)。
"""

import argparse
import hashlib
import json
import sys
from pathlib import Path

QUESTION_KINDS = ["comprehension", "summaryTrueFalse", "fillInTheBlank", "written"]

# 類型の ID。定義は documents/quality-check-macos.md の「問いを読んで良し悪しを付ける」
REVIEW_CATEGORIES = [
    "answerFormMismatch",
    "unclearQuestion",
    "answerNotInText",
    "wrongModelAnswer",
    "multipleCorrectAnswers",
    "copiedText",
    "answerableWithoutReading",
    "trivialDetail",
    "other",
]

# 読む人に見せる前の読書の本文の文字数。前の読書の本文は端末内のモデルの文脈の残りいっぱい (数千文字) まで渡されるが、
# 問いは今回の読書の本文から作るよう頼んでおり、全部を見せると 300 問を読む量が数倍になるため、今回の読書に近い側の 1000 文字に絞る。
PREVIOUS_READING_SHOWN_CHARACTERS = 1000


def read_jsonl(path: Path):
    """JSON Lines のファイル `path` の各行を読んだ値の一覧を返す。空の行は読み飛ばす。"""
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]


def write_jsonl(path: Path, values) -> None:
    """`values` を 1 つ 1 行の JSON Lines で `path` に書く (上書き)。"""
    path.write_text("".join(json.dumps(value, ensure_ascii=False, sort_keys=True) + "\n" for value in values), encoding="utf-8")


def sampled_attempts(attempts, seed: str, per_kind: int):
    """利用者に出る問い (`status` が accepted) から、種類ごとに `per_kind` 問ずつ選んで、選んだ順に返す。

    順は、読書の ID・指示の文の候補・問いの位置に `seed` を付けた文字列の SHA-256 で決める (同じ入力なら同じ問いを選ぶため)。
    種類の中で足りない時はその種類の全部を選ぶ。返す順は `QUESTION_KINDS` の順に種類ごと。
    """
    selected = []
    for question_kind in QUESTION_KINDS:
        selected += sorted(
            (attempt for attempt in attempts if attempt["status"] == "accepted" and attempt["questionKind"] == question_kind),
            key=lambda attempt: hashlib.sha256(
                "\n".join([seed, attempt["readingID"], attempt["questionPromptCandidate"], str(attempt["questionPlanIndex"])]).encode()
            ).hexdigest(),
        )[:per_kind]
    return selected


def blinded_question(question_id: str, attempt):
    """問い `attempt` から、読む人に渡す値 (どの指示の文の候補・どの読書が作ったかを除いたもの) を返す。"""
    previous_text = attempt["previousReadingText"]
    return {
        "id": question_id,
        "questionKind": attempt["questionKind"],
        "questionText": attempt["questionText"],
        "choices": attempt.get("choices") or [],
        "modelAnswer": attempt["modelAnswer"],
        "evidenceQuote": attempt["evidenceQuote"],
        "currentReadingText": attempt["currentReadingText"],
        "previousReadingTextTail": previous_text[-PREVIOUS_READING_SHOWN_CHARACTERS:],
        "previousReadingTextOmittedCharacterCount": max(0, len(previous_text) - PREVIOUS_READING_SHOWN_CHARACTERS),
    }


def sample(attempts_path: Path, output_directory: Path, seed: str, per_kind: int, batch_size: int) -> None:
    """`sample` のサブコマンド。モジュールのヘッダーのとおりに選んで書く。問いの ID は `q` と 3 桁の通し番号。"""
    # 種類ごとに選んだ問いを混ぜて並べる (1 つの batch が 1 つの種類だけにならず、読む人ごとの付け方の癖が種類の差に出ないため)
    selected = sorted(
        sampled_attempts(read_jsonl(attempts_path), seed, per_kind),
        key=lambda attempt: hashlib.sha256(
            "\n".join([seed, "order", attempt["readingID"], attempt["questionPromptCandidate"], str(attempt["questionPlanIndex"])]).encode()
        ).hexdigest(),
    )
    output_directory.mkdir(parents=True, exist_ok=True)
    question_ids = ["q%03d" % (index + 1) for index in range(len(selected))]
    write_jsonl(
        output_directory / "key.jsonl",
        [
            {
                "id": question_id,
                "readingID": attempt["readingID"],
                "questionPromptCandidate": attempt["questionPromptCandidate"],
                "questionPlanIndex": attempt["questionPlanIndex"],
                "questionKind": attempt["questionKind"],
            }
            for question_id, attempt in zip(question_ids, selected)
        ],
    )
    for batch_start in range(0, len(selected), batch_size):
        write_jsonl(
            output_directory / ("batch-%02d.jsonl" % (batch_start // batch_size + 1)),
            [blinded_question(question_id, attempt) for question_id, attempt in zip(question_ids[batch_start : batch_start + batch_size], selected[batch_start : batch_start + batch_size])],
        )
    print(json.dumps({"selectedCount": len(selected), "byKind": {kind: sum(1 for attempt in selected if attempt["questionKind"] == kind) for kind in QUESTION_KINDS}}, ensure_ascii=False))


def validated_labels(labels, question_ids):
    """付けた結果 `labels` が、選んだ問い `question_ids` のどれにも 1 つずつ付いていて、類型と良し悪しが定義どおりかを確かめ、ID ごとの辞書で返す。

    定義と違う時は ValueError を投げる (付け忘れ・類型の書き間違いを数に入れないため)。
    """
    by_id = {}
    for label in labels:
        if label["id"] in by_id:
            raise ValueError("同じ問いに 2 回付けている: " + label["id"])
        if label["verdict"] not in ("good", "bad"):
            raise ValueError("良し悪しは good か bad: " + label["id"])
        unknown_categories = [category for category in label.get("categories", []) if category not in REVIEW_CATEGORIES]
        if unknown_categories:
            raise ValueError("定義に無い類型: " + label["id"] + " " + ",".join(unknown_categories))
        if (label["verdict"] == "bad") != bool(label.get("categories")):
            raise ValueError("悪い問いには類型を 1 つ以上付け、良い問いには付けない: " + label["id"])
        by_id[label["id"]] = label
    missing = sorted(set(question_ids) - set(by_id))
    extra = sorted(set(by_id) - set(question_ids))
    if missing or extra:
        raise ValueError("付けていない問い: " + ",".join(missing) + " / 選んでいない問い: " + ",".join(extra))
    return by_id


def percent_text(numerator: float, denominator: float) -> str:
    """割合 `numerator / denominator` を小数 1 桁の百分率の文にして返す。`denominator` が 0 の時は「-」。"""
    return "-" if denominator == 0 else "%.1f%%" % (numerator * 100 / denominator)


def summary_text(attempts, keys, labels_by_id) -> str:
    """`summarize` のサブコマンドが出す Markdown を返す。表は 2 つ: 種類ごとの予定・利用者に出る・読んだ・悪い問いの数と割合、類型ごとの数と割合 (種類ごと)。

    `keys` は `key.jsonl` の値 (問いの種類を持つ)、`labels_by_id` は `validated_labels` が返した値。
    """
    accepted_counts = {kind: sum(1 for attempt in attempts if attempt["status"] == "accepted" and attempt["questionKind"] == kind) for kind in QUESTION_KINDS}
    planned_counts = {kind: sum(1 for attempt in attempts if attempt["questionKind"] == kind) for kind in QUESTION_KINDS}
    reviewed = {kind: [labels_by_id[key["id"]] for key in keys if key["questionKind"] == kind] for kind in QUESTION_KINDS}
    weighted_bad_rate_numerator = sum(
        sum(1 for label in reviewed[kind] if label["verdict"] == "bad") / len(reviewed[kind]) * accepted_counts[kind] for kind in QUESTION_KINDS if reviewed[kind]
    )
    weighted_denominator = sum(accepted_counts[kind] for kind in QUESTION_KINDS if reviewed[kind])
    lines = [
        "| 問いの種類 | 予定した問い | 利用者に出る問い | 読んだ問い | 悪い問い | 悪い問いの割合 |",
        "| --- | ---: | ---: | ---: | ---: | ---: |",
    ]
    for kind in QUESTION_KINDS:
        bad_count = sum(1 for label in reviewed[kind] if label["verdict"] == "bad")
        lines.append("| %s | %d | %d | %d | %d | %s |" % (kind, planned_counts[kind], accepted_counts[kind], len(reviewed[kind]), bad_count, percent_text(bad_count, len(reviewed[kind]))))
    lines.append(
        "| 全部 (利用者に出る問いの数で重み付け) | %d | %d | %d | %d | %s |"
        % (
            sum(planned_counts.values()),
            sum(accepted_counts.values()),
            len(labels_by_id),
            sum(1 for label in labels_by_id.values() if label["verdict"] == "bad"),
            percent_text(weighted_bad_rate_numerator, weighted_denominator),
        )
    )
    lines += [
        "",
        "| 類型 | " + " | ".join(QUESTION_KINDS) + " | 全部 (利用者に出る問いの数で重み付けした割合) |",
        "| --- | " + " | ".join("---:" for _ in QUESTION_KINDS) + " | ---: |",
    ]
    for category in REVIEW_CATEGORIES:
        counts = {kind: sum(1 for label in reviewed[kind] if category in label.get("categories", [])) for kind in QUESTION_KINDS}
        lines.append(
            "| %s | %s | %s |"
            % (
                category,
                " | ".join("%d (%s)" % (counts[kind], percent_text(counts[kind], len(reviewed[kind]))) for kind in QUESTION_KINDS),
                percent_text(sum(counts[kind] / len(reviewed[kind]) * accepted_counts[kind] for kind in QUESTION_KINDS if reviewed[kind]), weighted_denominator),
            )
        )
    return "\n".join(lines) + "\n"


def summarize(attempts_path: Path, directory: Path) -> None:
    """`summarize` のサブコマンド。付けた結果を確かめてから表を標準出力に書く。"""
    keys = read_jsonl(directory / "key.jsonl")
    labels = [label for path in sorted(directory.glob("labels-*.jsonl")) for label in read_jsonl(path)]
    sys.stdout.write(summary_text(read_jsonl(attempts_path), keys, validated_labels(labels, [key["id"] for key in keys])))


def main() -> None:
    """引数を読み、サブコマンドを実行する。"""
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    subparsers = parser.add_subparsers(dest="command", required=True)
    sample_parser = subparsers.add_parser("sample")
    sample_parser.add_argument("attempts", type=Path)
    sample_parser.add_argument("output", type=Path)
    sample_parser.add_argument("--seed", required=True)
    # issue 186 の完了条件の 300 問以上を、4 種類に同じ数ずつ割り当てて超える数
    sample_parser.add_argument("--per-kind", type=int, default=80)
    # 1 人の読む人 (agent) に渡す量。今回の読書の本文 (1 問 800〜1600 文字) と前の読書の本文 (1000 文字) を 40 問で約 10 万文字にし、1 回の文脈に収まる量にした
    sample_parser.add_argument("--batch-size", type=int, default=40)
    summarize_parser = subparsers.add_parser("summarize")
    summarize_parser.add_argument("attempts", type=Path)
    summarize_parser.add_argument("directory", type=Path)
    arguments = parser.parse_args()
    if arguments.command == "sample":
        sample(arguments.attempts, arguments.output, arguments.seed, arguments.per_kind, arguments.batch_size)
    else:
        summarize(arguments.attempts, arguments.directory)


if __name__ == "__main__":
    main()
