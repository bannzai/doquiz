import Foundation

/// 端末内のモデルが返した値から、種類 `questionKind` の、保存していない問い (`readingSession` は nil) を組み立てて返す。
///
/// `questionText`・`modelAnswer`・`evidenceQuote` はモデルが返した問いの文・模範の答え・根拠の引用。
/// `wrongChoices` はモデルが返した誤りの選択肢で、四択の時だけ使う。
/// 選択肢は、四択なら模範の答えと `wrongChoices` を合わせて、模範の答えが決まった位置に来ないように並べ替えたもの、
/// 要約の正誤なら `summaryTrueFalseChoices`、穴埋めと記述なら空。
/// 冪等ではない: 呼ぶたびに問いの `id`・作った日時・四択の選択肢の順が変わる。
func assembleQuestion(
    questionKind: QuestionKind,
    questionText: String,
    modelAnswer: String,
    wrongChoices: [String],
    evidenceQuote: String
) -> Question {
    let choices: [String]
    switch questionKind {
    case .comprehension:
        choices = ([modelAnswer] + wrongChoices).shuffled()
    case .summaryTrueFalse:
        choices = summaryTrueFalseChoices
    case .fillInTheBlank, .written:
        choices = []
    }
    return Question(
        id: UUID(),
        createdDateTime: Date(),
        kind: questionKind,
        text: questionText,
        choices: choices,
        modelAnswer: modelAnswer,
        evidenceQuote: evidenceQuote,
        readingSession: nil
    )
}

/// 問い 1 問を作ろうとした結果。品質チェックの報告 (`DoquizQualityCheck`) に、モデルが返した問いの数と、検査で捨てた問いと理由、失敗を出すために渡す。
enum QuestionAttempt {
    /// モデルが返し、検査 (`questionRejectionReason`) を通った問い。
    case accepted(Question)
    /// モデルが返したが、検査で捨てた問いと、捨てた理由。
    case rejected(Question, QuestionRejectionReason)
    /// モデルが問いを返せなかった時の error。
    case failed(any Error)
}

/// `questionPlans` (`planQuestions` が返した、問い 1 問ごとの種類と本文) の順に `makeQuestion` で問いを作り、`questionRejectionReason` が捨てなかった問いだけを返す。
///
/// `selectedQuestionKinds` は本の出題の設定で選ばれた問いの種類。`makeQuestion` は問い 1 問を作る処理 (実物はモデルを 1 回呼ぶ) で、`questionPlans` の中の位置と、その位置の問いの種類と本文を受け取る。
/// `recordQuestionAttempt` は、問い 1 問ごとの結果 (通った・捨てた・失敗した) を `questionPlans` の順に受け取る。中止は渡さない。
///
/// - `makeQuestion` がエラー (端末内のモデルの、安全のための制限・拒否・一度に受け取れる量の超過など) を投げた時は、その 1 問を作らずに残りを続ける
///   (本文の一部が制限に当たっても、ほかの部分から作れた問いを出すため)
/// - 返す問いが 1 問も無く、失敗した問いがあった時は、最初のエラーを投げる
/// - 失敗が 1 回も無く、作った問いが検査ですべて捨てられた時は、エラーを投げずに空の配列を返す
/// - 中止 (`CancellationError`) は、受け取った時点でそのまま投げ、残りの問いを作らない
///
/// 端末内のモデルのエラーの型 (`LanguageModelError`) で受けるエラーを絞らないのは、この型が iOS 27 の SDK にしか無く、
/// iOS 26 の SDK でビルドする CodeQL の解析 (`.github/workflows/codeql.yml` の `analyze-swift`) でコンパイルできないため。
func collectAcceptableQuestions(
    questionPlans: [(questionKind: QuestionKind, currentReadingText: String, previousReadingText: String)],
    selectedQuestionKinds: [QuestionKind],
    makeQuestion: @MainActor (Int, (questionKind: QuestionKind, currentReadingText: String, previousReadingText: String)) async throws -> Question,
    // 既定で何もしないのは、アプリの画面は問いごとの結果を出さず、品質チェックだけが受け取るため
    recordQuestionAttempt: (QuestionAttempt) -> Void = { _ in }
) async throws -> [Question] {
    var questions: [Question] = []
    var firstError: (any Error)?
    for (questionPlanIndex, questionPlan) in questionPlans.enumerated() {
        do {
            let question = try await makeQuestion(questionPlanIndex, questionPlan)
            if let rejectionReason = questionRejectionReason(
                question: question,
                selectedQuestionKinds: selectedQuestionKinds,
                currentReadingText: questionPlan.currentReadingText,
                previousReadingText: questionPlan.previousReadingText
            ) {
                recordQuestionAttempt(.rejected(question, rejectionReason))
            } else {
                recordQuestionAttempt(.accepted(question))
                questions.append(question)
            }
        } catch let cancellationError as CancellationError {
            throw cancellationError
        } catch {
            recordQuestionAttempt(.failed(error))
            firstError = firstError ?? error
        }
    }
    if questions.isEmpty, let firstError {
        throw firstError
    }
    return questions
}
