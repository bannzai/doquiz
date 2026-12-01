/// 四択の問いの選択肢の数。問いの種類の定義 (`QuestionKind.comprehension` は四択) による。
let comprehensionChoiceCount = 4

/// モデルが返した問いを、利用者に出さずに捨てた理由。
///
/// 品質チェックの報告 (`DoquizQualityCheck`) に、問いが検査のどの条件で落ちたかを出すために、捨てた理由を見分ける。
nonisolated enum QuestionRejectionReason: String, Codable, Equatable {
    /// 種類が、本の出題の設定で選ばれた種類に無い。
    case kindNotSelected
    /// 根拠の引用が空 (空白と改行だけを含む)。
    case evidenceQuoteEmpty
    /// 根拠の引用が、モデルに渡した本文のどちらにも含まれない。
    case evidenceQuoteNotInReadingText
    /// 四択・要約の正誤で、選択肢の中に模範の答えが無い。
    case modelAnswerNotInChoices
    /// 四択で、選択肢が互いに違う `comprehensionChoiceCount` 個になっていない。
    case choicesNotDistinct
}

/// 端末内のモデルが返した内容から作った `question` を、利用者に出してよい時は nil を、出さない時は捨てた理由を返す。
///
/// `selectedQuestionKinds` は本の出題の設定で選ばれた問いの種類。`currentReadingText` と `previousReadingText` は、
/// この問いを作る時にモデルに渡した本文 (`planQuestions` が返した 2 つ)。次の条件を上から順に確かめ、最初に当たった理由を返す。
///
/// - 種類が `selectedQuestionKinds` に無い (`kindNotSelected`)
/// - 根拠の引用が空 (`evidenceQuoteEmpty`) か、渡した本文のどちらにも含まれない (`evidenceQuoteNotInReadingText`)。回答の後に見せる引用が、本文に無い文になるのを防ぐ。
///   空白と改行は除いて比べる (ページの本文は画面の行ごとに改行が入っていて、モデルは行をつないだ文を引用として返しうるため)。
///   2 つの本文は別々に比べ、今回の本文の末尾と前の本文の先頭にまたがる引用は含まれないものとする
/// - 四択・要約の正誤で、選択肢の中に模範の答えが無い (`modelAnswerNotInChoices`)
/// - 四択で、選択肢が互いに違う `comprehensionChoiceCount` 個になっていない (`choicesNotDistinct`。同じ選択肢が 2 つあると、四択として成り立たないため)
func questionRejectionReason(
    question: Question,
    selectedQuestionKinds: [QuestionKind],
    currentReadingText: String,
    previousReadingText: String
) -> QuestionRejectionReason? {
    let evidenceQuote = question.evidenceQuote.filter { !$0.isWhitespace }
    guard selectedQuestionKinds.contains(question.kind) else {
        return .kindNotSelected
    }
    guard !evidenceQuote.isEmpty else {
        return .evidenceQuoteEmpty
    }
    guard currentReadingText.filter({ !$0.isWhitespace }).contains(evidenceQuote)
        || previousReadingText.filter({ !$0.isWhitespace }).contains(evidenceQuote)
    else {
        return .evidenceQuoteNotInReadingText
    }
    switch question.kind {
    case .comprehension:
        guard question.choices.contains(question.modelAnswer) else {
            return .modelAnswerNotInChoices
        }
        return question.choices.count == comprehensionChoiceCount && Set(question.choices).count == comprehensionChoiceCount
            ? nil : .choicesNotDistinct
    case .summaryTrueFalse:
        return question.choices.contains(question.modelAnswer) ? nil : .modelAnswerNotInChoices
    case .fillInTheBlank, .written:
        return nil
    }
}
