import Foundation
import Testing

@testable import Doquiz

/// 品質チェックの合格の基準 (`qualityCheckCriteriaResults`) と、採点役のモデルに渡す本文 (`qualityCheckGradingPassage`) を確かめる。
struct QualityCheckCriteriaTests {
    /// 採点 1 つを作る。`hasProblem` が true の時は、本文と関係が無いとした採点にする。
    private func makeGrade(hasProblem: Bool) -> QualityCheckQuestionGrade {
        QualityCheckQuestionGrade(
            graderModel: "onDevice",
            answerableFromText: true,
            questionMatchesAnswerForm: true,
            modelAnswerIsCorrect: true,
            relatedToText: !hasProblem,
            comment: ""
        )
    }

    /// 報告の問い 1 つを作る。
    private func makeQuestion(
        evidenceQuoteIsInCorrectText: Bool = true,
        evidenceQuoteIsOnlyInNonBodyText: Bool = false,
        grade: QualityCheckQuestionGrade?
    ) -> QualityCheckQuestion {
        QualityCheckQuestion(
            kind: "written",
            text: "問い",
            choices: [],
            modelAnswer: "答え",
            evidenceQuote: "引用",
            evidenceQuoteIsInCorrectText: evidenceQuoteIsInCorrectText,
            evidenceQuoteIsOnlyInNonBodyText: evidenceQuoteIsOnlyInNonBodyText,
            grade: grade,
            gradingError: grade == nil ? "採点に失敗した" : nil
        )
    }

    /// 問いが `questions` の、端末内のモデルで本文の文字列から問いを作った録画 1 本の結果を作る。
    private func makeRun(bookID: String = "gakumon", status: QualityCheckRunStatus = .ok, questions: [QualityCheckQuestion]) -> QualityCheckRun {
        QualityCheckRun(
            bookID: bookID,
            writingDirection: .horizontal,
            quizGenerationInput: .pageText,
            quizGenerationModel: "onDevice",
            status: status,
            reason: nil,
            capturedPages: [],
            correctPageMatchRates: [],
            questions: questions,
            rejectedQuestions: [],
            questionAttemptErrors: [],
            returnedQuestionCount: questions.count,
            pageSavingSeconds: nil,
            questionMakingSeconds: nil
        )
    }

    /// 全部の基準を満たす録画は合格で、満たさなかった項目が空になることを確かめる。
    @Test func 全部の基準を満たすと合格() {
        let results = qualityCheckCriteriaResults(runs: [makeRun(questions: (0..<5).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) })])
        #expect(results.count == 1)
        #expect(results[0].failedCriteria.isEmpty)
        #expect(results[0].questionCount == 5)
        #expect(results[0].gradedQuestionCount == 5)
    }

    /// 問いが 0 問の録画が 1 本でもあると不合格になり、ほかの録画に問いがあっても合格にならないことを確かめる。
    @Test func 問いが0問の録画があると不合格() {
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(bookID: "gakumon", questions: [makeQuestion(grade: makeGrade(hasProblem: false))]),
            makeRun(bookID: "kumonoito", questions: []),
        ])
        #expect(results[0].recordingCount == 2)
        #expect(results[0].recordingWithoutQuestionCount == 1)
        #expect(results[0].failedCriteria == ["問いが 0 問の録画が 1 本ある"])
    }

    /// 本文でない画面から作られた問いが 1 問でもあると不合格になり、0 問なら合格のままであることを確かめる (境界)。
    @Test func 本文でない画面から作られた問いが1問でもあると不合格() {
        let failed = qualityCheckCriteriaResults(runs: [
            makeRun(questions: [makeQuestion(grade: makeGrade(hasProblem: false))] + (0..<9).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) }
                + [makeQuestion(evidenceQuoteIsInCorrectText: true, evidenceQuoteIsOnlyInNonBodyText: true, grade: makeGrade(hasProblem: false))])
        ])
        #expect(failed[0].nonBodyQuestionCount == 1)
        #expect(failed[0].failedCriteria == ["本文でない画面から作られた問いが 1 問ある"])
    }

    /// 根拠の引用が本文にある問いの割合が下限 (0.9) ちょうどなら合格で、下回ると不合格になることを確かめる (境界)。
    @Test func 引用が本文にある問いの割合が下限を下回ると不合格() {
        #expect(
            qualityCheckCriteriaResults(runs: [
                makeRun(questions: (0..<9).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + [makeQuestion(evidenceQuoteIsInCorrectText: false, grade: makeGrade(hasProblem: false))])
            ])[0].failedCriteria.isEmpty
        )
        #expect(
            qualityCheckCriteriaResults(runs: [
                makeRun(questions: (0..<8).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + (0..<2).map { _ in makeQuestion(evidenceQuoteIsInCorrectText: false, grade: makeGrade(hasProblem: false)) })
            ])[0].failedCriteria == ["根拠の引用が本文にある問いが 8 / 10 問で、下限の 0.9 を下回る"])
    }

    /// 採点で合っていない項目のある問いの割合が上限 (0.2) ちょうどなら合格で、上回ると不合格になることを確かめる (境界)。
    @Test func 採点で合っていない問いの割合が上限を上回ると不合格() {
        #expect(
            qualityCheckCriteriaResults(runs: [
                makeRun(questions: (0..<4).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + [makeQuestion(grade: makeGrade(hasProblem: true))])
            ])[0].failedCriteria.isEmpty
        )
        let aboveLimit = qualityCheckCriteriaResults(runs: [
            makeRun(questions: (0..<3).map { _ in makeQuestion(grade: makeGrade(hasProblem: false)) } + (0..<2).map { _ in makeQuestion(grade: makeGrade(hasProblem: true)) })
        ])
        #expect(aboveLimit[0].gradedProblemQuestionCount == 2)
        #expect(aboveLimit[0].failedCriteria == ["採点で合っていない項目のある問いが 2 / 5 問で、上限の 0.2 を上回る"])
    }

    /// 採点できなかった問いがあると不合格になる (採点の失敗で、基準を見ないまま合格にしないため) ことを確かめる。
    @Test func 採点できなかった問いがあると不合格() {
        let results = qualityCheckCriteriaResults(runs: [makeRun(questions: [makeQuestion(grade: makeGrade(hasProblem: false)), makeQuestion(grade: nil)])])
        #expect(results[0].gradedQuestionCount == 1)
        #expect(results[0].failedCriteria == ["採点役のモデルが採点できなかった問いが 1 問ある"])
    }

    /// 飛ばした録画は基準の結果に入らず、全部を飛ばした問いの作り方は結果を持たないことと、問いの作り方ごとに分けて合算することを確かめる。
    @Test func 飛ばした録画を除き問いの作り方ごとに合算する() {
        let skippedRun = makeRun(status: .skipped, questions: [])
        #expect(qualityCheckCriteriaResults(runs: [skippedRun]).isEmpty)
        let results = qualityCheckCriteriaResults(runs: [
            makeRun(questions: [makeQuestion(grade: makeGrade(hasProblem: false))]),
            skippedRun,
            QualityCheckRun(
                bookID: "gakumon", writingDirection: .horizontal, quizGenerationInput: .pageImage, quizGenerationModel: "onDevice", status: .ok, reason: nil,
                capturedPages: [], correctPageMatchRates: [], questions: [], rejectedQuestions: [], questionAttemptErrors: [], returnedQuestionCount: 0,
                pageSavingSeconds: nil, questionMakingSeconds: nil
            ),
        ])
        #expect(results.map(\.quizGenerationInput) == [.pageText, .pageImage])
        #expect(results.map(\.recordingCount) == [1, 1])
        #expect(results[1].failedCriteria == ["問いが 0 問の録画が 1 本ある"])
    }

    /// 採点役のモデルに渡す本文は、引用のあるページとその前後 1 ページで、先頭と末尾のページでは範囲の外を足さないことを確かめる (境界)。
    @Test func 採点に渡す本文は引用のあるページと前後1ページ() {
        let pages = ["一ページ目の文", "二ページ目の文", "三ページ目の文", "四ページ目の文"]
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "三ページ目") == "二ページ目の文\n三ページ目の文\n四ページ目の文")
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "一ページ目") == "一ページ目の文\n二ページ目の文")
        #expect(qualityCheckGradingPassage(bodyPageTexts: pages, evidenceQuote: "四ページ目") == "三ページ目の文\n四ページ目の文")
    }

    /// 引用がどのページにも無い時は、引用に最も近いページを中心にし、ページが無い時は空の文を返すことを確かめる (境界)。
    @Test func 引用がどのページにも無い時は最も近いページを使う() {
        #expect(qualityCheckGradingPassage(bodyPageTexts: ["猫が庭で寝ていた", "犬が走った", "鳥が鳴いた"], evidenceQuote: "犬が走つた") == "猫が庭で寝ていた\n犬が走った\n鳥が鳴いた")
        #expect(qualityCheckGradingPassage(bodyPageTexts: ["猫が庭で寝ていた", "犬が走った", "鳥が鳴いた", "魚が跳ねた"], evidenceQuote: "魚が跳ねた日") == "鳥が鳴いた\n魚が跳ねた")
        #expect(qualityCheckGradingPassage(bodyPageTexts: [], evidenceQuote: "猫") == "")
    }
}
