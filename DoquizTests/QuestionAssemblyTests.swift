import Foundation
import Testing

@testable import Doquiz

/// 端末内のモデルが返した値から問いを組み立てる形 (`assembleQuestion`) と、問い 1 問ごとの失敗と検査の扱い (`collectAcceptableQuestions`) を、モデルを呼ばずに確かめる。
@MainActor struct QuestionAssemblyTests {
    /// 問い 1 問を作る処理の失敗を表す、テスト用のエラー。`label` でどの問いの失敗かを見分ける。
    private struct MakeQuestionError: Error, Equatable {
        /// どの問いの失敗かを表す文字列。
        let label: String
    }

    /// 本文 `currentReadingText` から記述の問いを 1 問作る計画を返す。
    private func makeQuestionPlan(
        currentReadingText: String
    ) -> (questionKind: QuestionKind, currentReadingText: String, previousReadingText: String) {
        (questionKind: .written, currentReadingText: currentReadingText, previousReadingText: "")
    }

    /// `evidenceQuote` を根拠の引用にした記述の問いを返す。渡した本文と同じ文字列なら検査を通る。
    private func makeWrittenQuestion(evidenceQuote: String) -> Question {
        assembleQuestion(
            questionKind: .written,
            questionText: "問いの文は何か。",
            modelAnswer: "模範の答え",
            wrongChoices: [],
            evidenceQuote: evidenceQuote
        )
    }

    /// 四択の選択肢は、模範の答えと誤りの選択肢 3 つを合わせた 4 つになり、問いの文・模範の答え・根拠の引用はモデルが返した値のまま入る。
    @Test func 四択は模範の答えと誤りの選択肢を合わせた四つになる() {
        let question = assembleQuestion(
            questionKind: .comprehension,
            questionText: "吾輩は何か",
            modelAnswer: "猫",
            wrongChoices: ["犬", "人", "鳥"],
            evidenceQuote: "吾輩は猫である。"
        )
        #expect(Set(question.choices) == ["猫", "犬", "人", "鳥"])
        #expect(question.choices.count == 4)
        #expect(question.kind == .comprehension)
        #expect(question.text == "吾輩は何か")
        #expect(question.modelAnswer == "猫")
        #expect(question.evidenceQuote == "吾輩は猫である。")
        #expect(question.readingSession == nil)
    }

    /// 四択の模範の答えは、決まった位置に来ない。同じ値から 100 回組み立てると、模範の答えの位置が 2 通り以上になる
    /// (並べ替えていれば、100 回とも同じ位置になる確率は 4 × (1/4)^100 で、起きないとみなせる)。
    @Test func 四択の模範の答えは決まった位置に来ない() {
        #expect(
            Set(
                (0..<100).map { _ in
                    assembleQuestion(
                        questionKind: .comprehension,
                        questionText: "吾輩は何か",
                        modelAnswer: "猫",
                        wrongChoices: ["犬", "人", "鳥"],
                        evidenceQuote: "吾輩は猫である。"
                    ).choices.firstIndex(of: "猫")
                }
            ).count >= 2
        )
    }

    /// 要約の正誤の選択肢は、モデルが誤りの選択肢を返していても「正しい」「誤り」の 2 つになる。
    @Test func 要約の正誤の選択肢は正しいと誤りの二つになる() {
        #expect(
            assembleQuestion(
                questionKind: .summaryTrueFalse,
                questionText: "吾輩は犬である",
                modelAnswer: "誤り",
                wrongChoices: ["余計な選択肢"],
                evidenceQuote: "吾輩は猫である。"
            ).choices == ["正しい", "誤り"]
        )
    }

    /// 穴埋めと記述は、モデルが誤りの選択肢を返していても選択肢が空になる。
    @Test(arguments: [QuestionKind.fillInTheBlank, .written])
    func 穴埋めと記述の選択肢は空になる(questionKind: QuestionKind) {
        #expect(
            assembleQuestion(
                questionKind: questionKind,
                questionText: "問いの文",
                modelAnswer: "猫",
                wrongChoices: ["余計な選択肢"],
                evidenceQuote: "吾輩は猫である。"
            ).choices.isEmpty
        )
    }

    /// 四択の選択肢と模範の答えに付いた先頭の記号は除かれ、記号を除いた問いは検査を通る。
    /// 1 つ目は owner が 2026-12-02 に実機で観測した「A.」「C.」の形 (issue #146)。
    @Test(arguments: [
        ("A. 猫", ["B. 犬", "C. 人", "D. 鳥"]),
        ("Ａ．猫", ["Ｂ．犬", "Ｃ．人", "Ｄ．鳥"]),
        ("1) 猫", ["2) 犬", "3) 人", "4) 鳥"]),
        ("ア. 猫", ["イ. 犬", "ウ. 人", "エ. 鳥"]),
        ("(a) 猫", ["(b) 犬", "（c）人", "d: 鳥"]),
    ])
    func 四択の選択肢の先頭の記号は除かれる(modelAnswer: String, wrongChoices: [String]) {
        let question = assembleQuestion(
            questionKind: .comprehension,
            questionText: "吾輩は何か",
            modelAnswer: modelAnswer,
            wrongChoices: wrongChoices,
            evidenceQuote: "吾輩は猫である。"
        )
        #expect(Set(question.choices) == ["猫", "犬", "人", "鳥"])
        #expect(question.modelAnswer == "猫")
        #expect(
            questionRejectionReason(
                question: question,
                selectedQuestionKinds: [.comprehension],
                currentReadingText: "吾輩は猫である。",
                previousReadingText: ""
            ) == nil
        )
    }

    /// 記号に似ているが記号でない先頭 (区切りの後が数字・区切りが無い・E 以降の英字・イニシャルの続く名前)、記号が一部の選択肢にしか無い時 (人名のイニシャル・略語)、同じ記号が 2 つある時、
    /// 記号だけの選択肢がある時は、選択肢をそのまま返す (記号の境界)。
    @Test(arguments: [
        ["1.5 倍", "2.5 倍", "3.5 倍", "4.5 倍"],
        ["1つ目", "2つ目", "3つ目", "4つ目"],
        ["A型", "B型", "C型", "D型"],
        ["E. 魚", "B. 犬", "C. 人", "D. 鳥"],
        ["D.カーネギー", "ドラッカー", "スマイルズ", "ヒル"],
        ["A.I.の活用", "紙の帳簿", "電話", "郵便"],
        ["C.S.ルイス", "C.S.フォレスター", "D.H.ロレンス", "A.A.ミルン"],
        ["A.ミルン", "B.ポター", "C.ルイス", "C.ディケンズ"],
        ["A.", "B. 犬", "C. 人", "D. 鳥"],
        ["猫", "犬", "人", "鳥"],
    ])
    func 記号でない先頭は残る(choices: [String]) {
        #expect(choicesWithoutLeadingLabels(choices: choices) == choices)
    }

    /// 要約の正誤・穴埋め・記述の模範の答えは、記号に見える先頭があっても変えない (記号を除くのは四択だけ)。
    @Test(arguments: [QuestionKind.summaryTrueFalse, .fillInTheBlank, .written])
    func 四択でない問いの模範の答えは変えない(questionKind: QuestionKind) {
        #expect(
            assembleQuestion(
                questionKind: questionKind,
                questionText: "問いの文",
                modelAnswer: "A. 猫",
                wrongChoices: [],
                evidenceQuote: "吾輩は猫である。"
            ).modelAnswer == "A. 猫"
        )
    }

    /// 途中の 1 問が失敗しても、残りの問いが、計画の順に返る。
    @Test func 一問が失敗しても残りの問いが返る() async throws {
        #expect(
            try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目", "三問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, questionPlan in
                    if questionPlan.currentReadingText == "二問目" {
                        throw MakeQuestionError(label: "二問目")
                    }
                    return makeWrittenQuestion(evidenceQuote: questionPlan.currentReadingText)
                }
            ).map(\.evidenceQuote) == ["一問目", "三問目"]
        )
    }

    /// 全部の問いが失敗した時は、最初の問いのエラーが投げられる。
    @Test func 全問が失敗した時は最初のエラーが投げられる() async {
        await #expect(throws: MakeQuestionError(label: "一問目")) {
            _ = try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, questionPlan in
                    throw MakeQuestionError(label: questionPlan.currentReadingText)
                }
            )
        }
    }

    /// 1 問が失敗し、残りの問いが検査で捨てられて 1 問も残らない時も、失敗した問いのエラーが投げられる。
    @Test func 失敗と検査で一問も残らない時は失敗のエラーが投げられる() async {
        await #expect(throws: MakeQuestionError(label: "二問目")) {
            _ = try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, questionPlan in
                    if questionPlan.currentReadingText == "二問目" {
                        throw MakeQuestionError(label: "二問目")
                    }
                    return makeWrittenQuestion(evidenceQuote: "本文に無い引用")
                }
            )
        }
    }

    /// 失敗が 1 回も無く、作った問いが検査ですべて捨てられた時は、エラーを投げずに 0 問が返る。計画が無い時も 0 問が返る。
    @Test func 失敗が無く検査で全問が捨てられた時は0問が返る() async throws {
        #expect(
            try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, _ in makeWrittenQuestion(evidenceQuote: "本文に無い引用") }
            ).isEmpty
        )
        #expect(
            try await collectAcceptableQuestions(
                questionPlans: [],
                selectedQuestionKinds: [.written],
                makeQuestion: { _, _ in throw MakeQuestionError(label: "呼ばれない") }
            ).isEmpty
        )
    }

    /// 検査で捨てられる問いと通る問いが混ざっている時は、通る問いだけが返る。
    @Test func 検査を通った問いだけが返る() async throws {
        #expect(
            try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, questionPlan in
                    makeWrittenQuestion(evidenceQuote: questionPlan.currentReadingText == "一問目" ? "本文に無い引用" : questionPlan.currentReadingText)
                }
            ).map(\.evidenceQuote) == ["二問目"]
        )
    }

    /// 中止は、先に作れた問いがあっても飲み込まれず、そのまま投げられる。
    @Test func 中止はそのまま投げられる() async {
        await #expect(throws: CancellationError.self) {
            _ = try await collectAcceptableQuestions(
                questionPlans: ["一問目", "二問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, questionPlan in
                    if questionPlan.currentReadingText == "二問目" {
                        throw CancellationError()
                    }
                    return makeWrittenQuestion(evidenceQuote: questionPlan.currentReadingText)
                }
            )
        }
    }

    /// 問い 1 問ごとの結果が、計画の順に、通った問い・捨てた問いと理由・失敗の error として渡されることを確かめる。中止は渡されない。
    @Test func 問いごとの結果が計画の順に渡される() async throws {
        var questionAttemptLabels: [String] = []
        _ = try await collectAcceptableQuestions(
            questionPlans: ["一問目", "二問目", "三問目"].map { makeQuestionPlan(currentReadingText: $0) },
            selectedQuestionKinds: [.written],
            makeQuestion: { _, questionPlan in
                switch questionPlan.currentReadingText {
                case "一問目":
                    return makeWrittenQuestion(evidenceQuote: "本文に無い引用")
                case "二問目":
                    throw MakeQuestionError(label: "二問目")
                default:
                    return makeWrittenQuestion(evidenceQuote: questionPlan.currentReadingText)
                }
            },
            recordQuestionAttempt: { questionAttempt in
                switch questionAttempt {
                case .accepted(let question):
                    questionAttemptLabels.append("通った \(question.evidenceQuote)")
                case .rejected(let question, let rejectionReason):
                    questionAttemptLabels.append("捨てた \(question.evidenceQuote) \(rejectionReason.rawValue)")
                case .failed(let error):
                    questionAttemptLabels.append("失敗 \((error as? MakeQuestionError)?.label ?? "")")
                }
            }
        )
        #expect(questionAttemptLabels == ["捨てた 本文に無い引用 evidenceQuoteNotInReadingText", "失敗 二問目", "通った 三問目"])
    }

    /// 中止は問いごとの結果として渡されず、そのまま投げられる。
    @Test func 中止は問いごとの結果に渡されない() async {
        var questionAttemptCount = 0
        await #expect(throws: CancellationError.self) {
            _ = try await collectAcceptableQuestions(
                questionPlans: ["一問目"].map { makeQuestionPlan(currentReadingText: $0) },
                selectedQuestionKinds: [.written],
                makeQuestion: { _, _ in throw CancellationError() },
                recordQuestionAttempt: { _ in questionAttemptCount += 1 }
            )
        }
        #expect(questionAttemptCount == 0)
    }
}
