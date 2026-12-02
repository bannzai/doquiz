import Foundation

/// 端末内のモデルが返した値から、種類 `questionKind` の、保存していない問い (`readingSession` は nil) を組み立てて返す。
///
/// `questionText`・`modelAnswer`・`evidenceQuote` はモデルが返した問いの文・模範の答え・根拠の引用。
/// `wrongChoices` はモデルが返した誤りの選択肢で、四択の時だけ使う。
/// 選択肢は、四択なら模範の答えと `wrongChoices` を合わせて、模範の答えが決まった位置に来ないように並べ替えたもの、
/// 要約の正誤なら `summaryTrueFalseChoices`、穴埋めと記述なら空。
/// 四択の模範の答えと選択肢は、先頭の記号を除いた文にする (`choicesWithoutLeadingLabels`。選択肢を並べ替えるため、記号が付いたままだと「A.」「C.」の順で出るため)。
/// 冪等ではない: 呼ぶたびに問いの `id`・作った日時・四択の選択肢の順が変わる。
func assembleQuestion(
    questionKind: QuestionKind,
    questionText: String,
    modelAnswer: String,
    wrongChoices: [String],
    evidenceQuote: String
) -> Question {
    let choices: [String]
    let assembledModelAnswer: String
    switch questionKind {
    case .comprehension:
        let choicesInModelOrder = choicesWithoutLeadingLabels(choices: [modelAnswer] + wrongChoices)
        assembledModelAnswer = choicesInModelOrder[0]
        choices = choicesInModelOrder.shuffled()
    case .summaryTrueFalse:
        assembledModelAnswer = modelAnswer
        choices = summaryTrueFalseChoices
    case .fillInTheBlank, .written:
        assembledModelAnswer = modelAnswer
        choices = []
    }
    return Question(
        id: UUID(),
        createdDateTime: Date(),
        kind: questionKind,
        text: questionText,
        choices: choices,
        modelAnswer: assembledModelAnswer,
        evidenceQuote: evidenceQuote,
        readingSession: nil
    )
}

/// 四択の選択肢の先頭に付いた記号。端末内のモデルが選択肢に「A.」を付けて返すことを、owner が 2026-12-02 に実機で観測したため
/// (issue https://github.com/bannzai/doquiz/issues/146 )。
///
/// 記号は、英字 A〜D・数字 1〜4・カタカナのア〜エ (全角と半角の英数字を含む) の 1 字を、区切り (「.」「)」「:」とその全角) で閉じるか、括弧で囲んだもの。
/// 区切りの直後が数字の時は記号と見なさない (「1.5 倍」のような数を、記号を除いて「5 倍」にしないため)。
/// 区切りの直後が英字と「.」の時も記号と見なさない (「C.S.ルイス」のような名前のイニシャルを削らないため)。
///
/// 定数ではなく関数にしているのは、`Regex` が `Sendable` でなく、大域の定数に置けないため。
func choiceLeadingLabelPattern() -> Regex<Substring> {
    #/^\s*(?:[(（]\s*[A-DＡ-Ｄa-dａ-ｄ1-4１-４アイウエ]\s*[)）]|[A-DＡ-Ｄa-dａ-ｄ1-4１-４アイウエ][.．)）:：])(?![0-9０-９])(?![A-Za-zＡ-Ｚａ-ｚ][.．])\s*/#
}

/// 四択の選択肢 `choices` のすべての先頭に、互いに違う記号 (`choiceLeadingLabelPattern`) があれば、記号を除いた選択肢を同じ順で返す。
/// 1 つでも記号が無いか、記号を除くと空になる選択肢があるか、同じ記号が 2 つ以上あれば、`choices` をそのまま返す。
/// 記号が互いに違うことを求めるのは、記号は選択肢を見分けるために順に付けるもので、「D.H.ロレンス」「D.カーネギー」のように
/// 同じ字で始まる名前を記号と見なさないため (PR https://github.com/bannzai/doquiz/pull/154 の Codex のレビューで指摘された)。
/// すべてにある時だけ除くのは、「D.カーネギー」「A.I.の活用」のように、記号と同じ形で始まる名前や略語の選択肢を書き換えないため
/// (記号はモデルが選択肢の全部に順に付けるもので、1 つだけに付くのは記号でない)。
func choicesWithoutLeadingLabels(choices: [String]) -> [String] {
    let labelMatches = choices.map { $0.prefixMatch(of: choiceLeadingLabelPattern()) }
    guard
        zip(choices, labelMatches).allSatisfy({ choice, labelMatch in
            // 記号が無い選択肢は、記号を除く条件 (すべてに記号がある) を満たさないため false
            labelMatch.map { $0.output.endIndex < choice.endIndex } ?? false
        })
    else {
        return choices
    }
    // 記号の字 (A・1・ア等) だけを比べるため、括弧・区切り・空白を除く
    guard
        Set(labelMatches.compactMap { $0.map { $0.output.filter { !"()（）.．)）:：".contains($0) && !$0.isWhitespace } } })
            .count == choices.count
    else {
        return choices
    }
    return zip(choices, labelMatches).map { choice, labelMatch in
        labelMatch.map { String(choice[$0.output.endIndex...]) } ?? choice
    }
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
