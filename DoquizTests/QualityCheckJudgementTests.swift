import Foundation
import Testing

@testable import Doquiz

/// 品質チェックの答えの判定の見本の数え方 (`qualityCheckJudgementSampleResults`) と報告の行 (`qualityCheckJudgementReportLines`) を確かめる。
struct QualityCheckJudgementTests {
    /// 判定するたびに決まった結果を順に返す判定の代わり。
    private actor ScriptedJudge {
        /// 次から返す結果。true と false は判定、nil は失敗。
        private var outcomes: [Bool?]

        /// `outcomes` を先頭から順に返す判定を作る。actor には memberwise initializer が作られないため手書きする。
        init(outcomes: [Bool?]) {
            self.outcomes = outcomes
        }

        /// 次の結果を返す。nil の時は失敗を投げる。
        func judge() throws -> Bool {
            let outcome = outcomes.removeFirst()
            guard let outcome else {
                throw QuizGenerationUnavailableError(reason: "判定に失敗")
            }
            return outcome
        }
    }

    /// 見本ごとに決めた回数だけ判定し、合っていると判定した回数・判定した回数・失敗を分けて数える。失敗は判定した回数に入れない。
    @Test func 判定と失敗を分けて数える() async throws {
        let samples = Array(judgementSamples.filter { $0.answerCase == .opposite || $0.answerCase == .paraphrase }.prefix(2))
        try #require(samples.count == 2)
        let scriptedJudge = ScriptedJudge(outcomes: [true, false, nil, true, true, true])

        let sampleResults = await qualityCheckJudgementSampleResults(judgementSamples: samples, repetitions: 3) { _, _ in
            try await scriptedJudge.judge()
        }

        #expect(sampleResults.map(\.sampleID) == samples.map(\.id))
        #expect(sampleResults.map(\.judgedCount) == [2, 3])
        #expect(sampleResults.map(\.correctJudgementCount) == [1, 3])
        #expect(sampleResults.map(\.judgementErrors.count) == [1, 0])
    }

    /// 期待どおりの回数は、言い換えでは合っているとした回数、ほかの場合では合っていないとした回数になる。
    @Test(arguments: [(JudgementSampleAnswerCase.paraphrase, 3), (.opposite, 1), (.partial, 1), (.copiedQuestion, 1)])
    func 期待どおりの回数は場合で決まる(answerCase: JudgementSampleAnswerCase, expectedJudgementCount: Int) {
        #expect(
            QualityCheckJudgementSampleResult(
                sampleID: "見本",
                questionKind: .written,
                questionLength: .short,
                answerCase: answerCase,
                judgedCount: 4,
                correctJudgementCount: 3,
                judgementErrors: []
            ).expectedJudgementCount == expectedJudgementCount
        )
    }

    /// 判定した組み合わせが無い時は、報告に判定の節を出さない。
    @Test func 判定が無い時は報告に節を出さない() {
        #expect(qualityCheckJudgementReportLines(judgementRuns: []).isEmpty)
    }

    /// 判定した組み合わせの行に、全部の回数・owner の画像の問いの回数・失敗の数が出て、期待どおりでない回のあった見本が一覧に出る。
    @Test func 報告に組み合わせごとの回数と外れた見本が出る() {
        let reportLines = qualityCheckJudgementReportLines(judgementRuns: [
            QualityCheckJudgementRun(
                judgementModel: "onDevice",
                judgementPromptCandidate: .pointsBeforeVerdict,
                status: .ok,
                reason: nil,
                sampleResults: [
                    QualityCheckJudgementSampleResult(
                        sampleID: ownerReportedJudgementSampleQuestionID + "/opposite/1",
                        questionKind: .written,
                        questionLength: .long,
                        answerCase: .opposite,
                        judgedCount: 2,
                        correctJudgementCount: 1,
                        judgementErrors: ["失敗の説明"]
                    ),
                    QualityCheckJudgementSampleResult(
                        sampleID: "kumo-written-short/paraphrase/1",
                        questionKind: .written,
                        questionLength: .short,
                        answerCase: .paraphrase,
                        judgedCount: 3,
                        correctJudgementCount: 3,
                        judgementErrors: []
                    ),
                ],
                judgingSeconds: 12
            )
        ])
        #expect(reportLines.contains("| onDevice | pointsBeforeVerdict | ok | 4 / 5 | 1 / 2 | 1 | 12 | 1 / 2 | 0 / 0 | 3 / 3 | 0 / 0 | 0 / 0 | 0 / 0 |  |"))
        #expect(reportLines.contains("- \(ownerReportedJudgementSampleQuestionID)/opposite/1: 期待どおり 1 / 2、失敗 1 (失敗の説明)"))
        #expect(!reportLines.contains { $0.hasPrefix("- kumo-written-short/paraphrase/1") })
    }

    /// 場合 × 問いの種類 × 問いの文の長さの表の行は、同じ区分の見本の期待どおりの回数と判定の回数を合算し、見本が無い区分は 0 / 0 になる。
    /// 期待どおりでない回があって失敗が無い見本は、一覧の行に括弧を付けない。
    @Test func 報告の表は区分ごとに合算し失敗の無い外れた見本に括弧を付けない() {
        let reportLines = qualityCheckJudgementReportLines(judgementRuns: [
            QualityCheckJudgementRun(
                judgementModel: "onDevice",
                judgementPromptCandidate: .pointsBeforeVerdict,
                status: .ok,
                reason: nil,
                sampleResults: [
                    QualityCheckJudgementSampleResult(
                        sampleID: "kumo-written-short/paraphrase/1",
                        questionKind: .written,
                        questionLength: .short,
                        answerCase: .paraphrase,
                        judgedCount: 3,
                        correctJudgementCount: 3,
                        judgementErrors: []
                    ),
                    QualityCheckJudgementSampleResult(
                        sampleID: "kumo-written-short/paraphrase/2",
                        questionKind: .written,
                        questionLength: .short,
                        answerCase: .paraphrase,
                        judgedCount: 2,
                        correctJudgementCount: 1,
                        judgementErrors: []
                    ),
                ],
                judgingSeconds: 5
            )
        ])
        #expect(reportLines.contains("| paraphrase | written | short | 4 / 5 |"))
        #expect(reportLines.contains("| paraphrase | written | long | 0 / 0 |"))
        // 見本のある区分と、場合・問いの種類・問いの文の長さのどれか 1 つだけが違う区分は、絞り込みの条件を 1 つでも落とすと 0 / 0 でなくなる
        #expect(reportLines.contains("| opposite | written | short | 0 / 0 |"))
        #expect(reportLines.contains("| paraphrase | fillInTheBlank | short | 0 / 0 |"))
        #expect(reportLines.contains("- kumo-written-short/paraphrase/2: 期待どおり 1 / 2、失敗 0"))
        #expect(!reportLines.contains { $0.hasPrefix("- kumo-written-short/paraphrase/1") })
    }

    /// 飛ばした組み合わせの行に、飛ばした理由が表の 1 欄に収まる形 (「|」を「/」に、改行を空白に) で出る
    /// (PR https://github.com/bannzai/doquiz/pull/184 のレビューで、report.txt に理由が出ないと指摘された)。
    @Test func 飛ばした組み合わせの行に理由が出る() {
        #expect(
            qualityCheckJudgementReportLines(judgementRuns: [
                QualityCheckJudgementRun(
                    judgementModel: "openAI",
                    judgementPromptCandidate: .pointsBeforeVerdict,
                    status: .skipped,
                    reason: "使えない | 理由\n2 行目",
                    sampleResults: [],
                    judgingSeconds: nil
                )
            ]).contains("| openAI | pointsBeforeVerdict | skipped | 0 / 0 | 0 / 0 | 0 | - | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 0 / 0 | 使えない / 理由 2 行目 |")
        )
    }
}
