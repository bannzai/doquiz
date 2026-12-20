import FoundationModels

/// クイズの操作 (端末内のモデルが使えるかを返す・問いを作る・回答を判定する)。
///
/// 呼び出し側はこの protocol だけを使い、Foundation Models を使う実物 (`FoundationModelsQuizEngine`) と、
/// 決めた値を返す偽物 (`FixedQuizEngine`) を差し替える。配るビルドは、同意の説明に同意した後に、
/// 本文を Anthropic (Claude) か Apple (PCC) のサーバーへ送る (OpenAI・Gemini へは、開発者メニューで選んだ開発用のビルドだけが送る。`quizGenerationSelection`)。
protocol QuizEngine {
    /// 端末内のモデルが使えるか。使えない時は `.unavailable` が理由を持つ。
    ///
    /// 使えない理由を表す型を別に作らず、Foundation Models の型をそのまま返す
    /// ( https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/availability-swift.enum )。
    var availability: SystemLanguageModel.Availability { get }

    /// 読んだ本文から問いを作って返す。
    ///
    /// `currentReadingPageTexts` は今回の読書のページの本文、`previousReadingPageTexts` は同じ本の前の読書のページの本文で、どちらも読んだ順。
    /// `questionKinds` と `questionGuidance` は本の出題の設定 (`Book` の同じ名前の値)。
    /// 返す問いは `questionKinds` に含まれる種類だけで、今回の読書の本文が空か、`questionKinds` が空なら空の配列を返す。
    /// 返す問いは保存しておらず、`readingSession` は nil (保存と読書の記録への紐づけは呼び出し側が行う)。
    /// 問いを作るモデルが問いを 1 問も作れずに失敗した時は、そのエラーを投げる。
    /// モデルは失敗しておらず、作った問いが検査ですべて捨てられた時は、エラーを投げずに空の配列を返す。
    func makeQuestions(
        currentReadingPageTexts: [String],
        previousReadingPageTexts: [String],
        questionKinds: [QuestionKind],
        questionGuidance: String?
    ) async throws -> [Question]

    /// 穴埋めか記述の `question` への答え `answerText` が合っているかを、モデルで判定して返す (どのモデルで判定するかは実装が決める)。
    ///
    /// 呼び出し側は、問いの種類で判定の方法を分ける `judge(question:answerText:)` を使う。
    /// モデルが判定を返せなかった時は、そのエラーを投げる。
    func judgeWithModel(question: Question, answerText: String) async throws -> Bool

    /// クイズの画面に小さく出す、問いを作った入力とモデルの組み合わせの文。出さない時は nil。
    ///
    /// 開発者メニューで選んだ組み合わせで作った問いかを、後から見分けるために出す。
    var quizGenerationLabelText: String? { get }
}

extension QuizEngine {
    /// 偽の `QuizEngine` は組み合わせを選ばないため、出さない。
    var quizGenerationLabelText: String? {
        nil
    }

    /// `question` への答え `answerText` が合っているかを返す。
    ///
    /// 四択と要約の正誤は、`answerText` (選んだ選択肢) が模範の答えと同じ文字列かで決め、モデルを使わない。
    /// 穴埋めと記述は `judgeWithModel` のモデルが決め、モデルが判定を返せなかった時はそのエラーを投げる。
    func judge(question: Question, answerText: String) async throws -> Bool {
        switch question.kind {
        case .comprehension, .summaryTrueFalse:
            return answerText == question.modelAnswer
        case .fillInTheBlank, .written:
            return try await judgeWithModel(question: question, answerText: answerText)
        }
    }
}
