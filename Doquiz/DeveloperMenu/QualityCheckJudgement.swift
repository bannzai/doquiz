#if DEBUG
    import Foundation

    /// 品質チェックで、答えの判定の見本 (`judgementSamples`) を、1 つのモデルと判定の指示の文の候補で判定した結果。
    nonisolated struct QualityCheckJudgementRun: Codable, Equatable {
        /// 判定したモデル (`QuizGenerationModel` の生の値か、偽のモデルの時は `qualityCheckFakeModelName`)。
        let judgementModel: String
        /// 答えを判定するモデルへの指示の文の候補。偽のモデルの時は使わない (偽のモデルは指示の文を見ないため)。
        let judgementPromptCandidate: JudgementPromptCandidate
        /// 結果の種類。モデルが使えない時は `skipped`。
        let status: QualityCheckRunStatus
        /// 飛ばした理由。判定した時は nil。
        let reason: String?
        /// 見本ごとの結果。見本の順。飛ばした時は空。
        let sampleResults: [QualityCheckJudgementSampleResult]
        /// 判定し終えるまでにかかった秒数。飛ばした時は nil。
        let judgingSeconds: Double?
    }

    /// 品質チェックで、判定の見本 1 件を何回か判定した結果。
    nonisolated struct QualityCheckJudgementSampleResult: Codable, Equatable {
        /// 見本 (`JudgementSample.id`)。
        let sampleID: String
        /// 見本の問いの種類。
        let questionKind: QuestionKind
        /// 見本の問いの文の長さ。
        let questionLength: JudgementSampleQuestionLength
        /// 見本の利用者の答えの場合。
        let answerCase: JudgementSampleAnswerCase
        /// モデルが判定を返した回数。
        let judgedCount: Int
        /// モデルが合っていると判定した回数。
        let correctJudgementCount: Int
        /// モデルが判定を返せなかった時の失敗の説明。判定した順。
        let judgementErrors: [String]

        /// 期待どおりの判定 (`JudgementSampleAnswerCase.expectsCorrect`) だった回数。
        var expectedJudgementCount: Int {
            answerCase.expectsCorrect ? correctJudgementCount : judgedCount - correctJudgementCount
        }
    }

    /// 品質チェックで判定の見本 1 件を判定する回数の既定。
    ///
    /// 5 にした理由: 判定するモデルの出力は呼ぶたびに変わり、1 回では候補の違いとぶれを見分けられない。99 件 × 5 回 = 495 回は、
    /// 端末内のモデルの判定 1 回を 1〜3 秒として 1 つの候補で 10〜25 分に収まり、候補 4 つを 1 回の実行で比べられるため (秒数は報告の `judgingSeconds` で確かめる)。
    nonisolated let qualityCheckDefaultJudgementRepetitions = 5

    /// 見本 `judgementSamples` を 1 件ずつ `repetitions` 回、`judge` で判定して、見本ごとの結果を見本の順に返す。
    ///
    /// `judge` は見本の問い (`judgementSampleQuizQuestion`) と利用者の答えを受け取って、合っていると判定したかを返す (アプリの判定と同じ `QuizEngine.judgeWithModel` を渡す)。
    /// 判定が失敗した回は、判定した回数に入れず、失敗の説明を残す (失敗を合っていないと数えると、合っていない答えの期待どおりの回数が増えて見えるため)。
    /// 冪等ではない: モデルの判定は呼ぶたびに変わる。
    func qualityCheckJudgementSampleResults(
        judgementSamples: [JudgementSample],
        repetitions: Int,
        judge: (Question, String) async throws -> Bool
    ) async -> [QualityCheckJudgementSampleResult] {
        var sampleResults: [QualityCheckJudgementSampleResult] = []
        for judgementSample in judgementSamples {
            var judgements: [Bool] = []
            var judgementErrors: [String] = []
            for _ in 0..<repetitions {
                do {
                    judgements.append(try await judge(judgementSampleQuizQuestion(judgementSample: judgementSample), judgementSample.answerText))
                } catch {
                    judgementErrors.append("\(error)")
                }
            }
            sampleResults.append(
                QualityCheckJudgementSampleResult(
                    sampleID: judgementSample.id,
                    questionKind: judgementSample.question.kind,
                    questionLength: judgementSample.question.questionLength,
                    answerCase: judgementSample.answerCase,
                    judgedCount: judgements.count,
                    correctJudgementCount: judgements.filter { $0 }.count,
                    judgementErrors: judgementErrors
                )
            )
        }
        return sampleResults
    }

    /// `judgementRuns` を人が読むテキストの行にして返す。判定した組み合わせが無い時は空。
    ///
    /// 組み合わせごとに、場合 × 問いの種類 × 問いの文の長さの「期待どおりの回数 / 判定した回数」の表 (Markdown の表。PR の本文にそのまま貼れるため) と、
    /// owner が実機で見た問い (`ownerReportedJudgementSampleQuestionID`) の見本の行と、期待どおりでない回があった見本の一覧を並べる。
    func qualityCheckJudgementReportLines(judgementRuns: [QualityCheckJudgementRun]) -> [String] {
        guard !judgementRuns.isEmpty else {
            return []
        }
        let cells = JudgementSampleAnswerCase.allCases.flatMap { answerCase in
            [QuestionKind.fillInTheBlank, .written].flatMap { questionKind in
                JudgementSampleQuestionLength.allCases.map { (answerCase: answerCase, questionKind: questionKind, questionLength: $0) }
            }
        }
        return
            [
                "",
                "## 答えの判定の見本",
                "",
                "欄は「期待どおりだった回数 / モデルが判定した回数」。期待は同じ意味の言い換えだけを合っているとし、ほかを合っていないとする。判定の失敗は回数に入れず、失敗の欄に数える。",
                "",
                "| モデル | 判定の指示の文 | 状態 | 全部 | owner の画像の問い | 失敗 | 秒数 | "
                    + JudgementSampleAnswerCase.allCases.map(\.rawValue).joined(separator: " | ") + " |",
                "| --- | --- | --- | --- | --- | --- | --- | " + JudgementSampleAnswerCase.allCases.map { _ in "---" }.joined(separator: " | ") + " |",
            ]
            + judgementRuns.map { judgementRun in
                "| "
                    + ([
                        judgementRun.judgementModel,
                        judgementRun.judgementPromptCandidate.rawValue,
                        judgementRun.status.rawValue,
                        qualityCheckJudgementCountText(sampleResults: judgementRun.sampleResults),
                        qualityCheckJudgementCountText(
                            sampleResults: judgementRun.sampleResults.filter { $0.sampleID.hasPrefix(ownerReportedJudgementSampleQuestionID + "/") }
                        ),
                        "\(judgementRun.sampleResults.map(\.judgementErrors.count).reduce(0, +))",
                        judgementRun.judgingSeconds.map { qualityCheckNumberText(number: $0) } ?? "-",  // 飛ばした組み合わせの印 (値が無い欄を 0 と読み違えないため)
                    ]
                    + JudgementSampleAnswerCase.allCases.map { answerCase in
                        qualityCheckJudgementCountText(sampleResults: judgementRun.sampleResults.filter { $0.answerCase == answerCase })
                    })
                    .joined(separator: " | ") + " |"
            }
            + judgementRuns.filter { $0.status != .skipped }.flatMap { judgementRun in
                [
                    "",
                    "### \(judgementRun.judgementModel) × \(judgementRun.judgementPromptCandidate.rawValue)",
                    "",
                    "| 場合 | 種類 | 問いの文 | 期待どおり / 判定 |",
                    "| --- | --- | --- | --- |",
                ]
                    + cells.map { cell in
                        "| \(cell.answerCase.rawValue) | \(cell.questionKind.rawValue) | \(cell.questionLength.rawValue) | "
                            + qualityCheckJudgementCountText(
                                sampleResults: judgementRun.sampleResults.filter {
                                    $0.answerCase == cell.answerCase && $0.questionKind == cell.questionKind && $0.questionLength == cell.questionLength
                                }
                            ) + " |"
                    }
                    + ["", "期待どおりでない回があった見本:", ""]
                    + judgementRun.sampleResults.filter { $0.expectedJudgementCount < $0.judgedCount || !$0.judgementErrors.isEmpty }.map { sampleResult in
                        "- \(sampleResult.sampleID): 期待どおり \(sampleResult.expectedJudgementCount) / \(sampleResult.judgedCount)、失敗 \(sampleResult.judgementErrors.count)"
                            // 失敗が無い見本は括弧ごと書かない (空の括弧を、失敗の説明が空だったと読み違えないため)
                            + (sampleResult.judgementErrors.first.map { " (\($0.replacing("\n", with: " ")))" } ?? "")
                    }
            }
    }

    /// `sampleResults` の期待どおりの回数と判定した回数を合算して「期待どおり / 判定」の文にして返す。
    private func qualityCheckJudgementCountText(sampleResults: [QualityCheckJudgementSampleResult]) -> String {
        "\(sampleResults.map(\.expectedJudgementCount).reduce(0, +)) / \(sampleResults.map(\.judgedCount).reduce(0, +))"
    }
#endif
