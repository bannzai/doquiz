#if DEBUG
    import Foundation
    import FoundationModels

    /// 採点役のモデルが返す、問い 1 問の採点。報告には `QualityCheckQuestionGrade` にして書く。
    @Generable(description: "読書の理解を確かめるクイズの問い 1 問の採点")
    nonisolated struct GeneratedQuestionGrade {
        /// 本文を読めば答えられる問いか。
        @Guide(description: "渡した本文を読めば答えられる問いなら true。本文に書かれていないことを聞いている時は false")
        var answerableFromText: Bool
        /// 問いの文と答えの形が合っているか。
        @Guide(
            description: "問いの文と答えの形 (問いの種類) が合っているなら true。正誤の問いなのに何かを答えさせる文になっている、穴埋めの問いに空欄が無い、四択の選択肢に模範の答えが無いか同じ選択肢がある時は false"
        )
        var questionMatchesAnswerForm: Bool
        /// 模範の答えが本文に照らして正しいか。
        @Guide(description: "模範の答えが本文に照らして正しいなら true")
        var modelAnswerIsCorrect: Bool
        /// 問いが本文の内容と関係があるか。
        @Guide(description: "問いが本文の内容についての問いなら true。本の名前・著者・目次・索引・奥付・出典・アプリの画面や操作・通知についての問いは false")
        var relatedToText: Bool
        /// 採点の理由。
        @Guide(description: "判定の理由を日本語の 1 文で")
        var comment: String
    }

    /// 採点役のモデルへの指示。
    private let questionGradingInstructions = """
        あなたは、本を読み終えた人に出す理解確認のクイズを採点する人です。
        渡された本文と問い 1 問を読み、問いが本文に照らして良い問いかを項目ごとに判定します。甘く判定せず、迷う時は false にします。
        """

    /// `questionKind` の問いの答えの形を、採点役のモデルに渡す文にして返す。
    func questionGradingAnswerFormText(questionKind: QuestionKind) -> String {
        switch questionKind {
        case .comprehension:
            "四択 (選択肢から 1 つを選ぶ)"
        case .summaryTrueFalse:
            "正誤 (要約の文が本文と合っているかを、正しい・誤りの 2 つから選ぶ)"
        case .fillInTheBlank:
            "穴埋め (問いの文の空欄に入る言葉を入力する)"
        case .written:
            "記述 (文で答える)"
        }
    }

    /// `question` を、本文 `passage` (`qualityCheckGradingPassage`) に照らして `graderModel` のモデルで採点して返す。
    ///
    /// 問いごとに新しいセッションを作る (前の問いの採点が次の採点に混ざらないようにするため)。
    /// 冪等ではない: モデルの出力は呼ぶたびに変わる。モデルが使えない時と、出力を返せなかった時は失敗を返す。
    /// - Parameters:
    ///   - apiKey: OpenAI と Gemini で採点する時の API キー (環境変数から読んだもの。`qualityCheckAPIKeys`)
    ///   - isGraderModelAvailable: 採点役のモデルが使えるか (`quizGenerationModelState` の答え)
    func gradeQuestion(
        question: Question,
        passage: String,
        graderModel: QuizGenerationModel,
        apiKey: String?,
        isGraderModelAvailable: Bool
    ) async -> Result<QualityCheckQuestionGrade, QualityCheckGradingError> {
        guard isGraderModelAvailable else {
            return .failure(QualityCheckGradingError(description: "採点役のモデル (\(graderModel.rawValue)) が使えない"))
        }
        #if compiler(>=6.4)
            do {
                let generatedQuestionGrade = try await makeLanguageModelSession(
                    languageModel: quizLanguageModel(quizGenerationModel: graderModel, apiKey: apiKey),
                    instructions: questionGradingInstructions
                )
                .respond(
                    to: Prompt(
                        """
                        本文:
                        \(passage)

                        問いの種類: \(questionGradingAnswerFormText(questionKind: question.kind))
                        問い: \(question.text)
                        選択肢: \(question.choices.isEmpty ? "なし" : question.choices.joined(separator: " / "))
                        模範の答え: \(question.modelAnswer)
                        根拠として示した本文の引用: \(question.evidenceQuote)
                        """
                    ),
                    generating: GeneratedQuestionGrade.self
                )
                .content
                return .success(
                    QualityCheckQuestionGrade(
                        graderModel: graderModel.rawValue,
                        answerableFromText: generatedQuestionGrade.answerableFromText,
                        questionMatchesAnswerForm: generatedQuestionGrade.questionMatchesAnswerForm,
                        modelAnswerIsCorrect: generatedQuestionGrade.modelAnswerIsCorrect,
                        relatedToText: generatedQuestionGrade.relatedToText,
                        comment: generatedQuestionGrade.comment
                    )
                )
            } catch {
                return .failure(QualityCheckGradingError(description: String(describing: error)))
            }
        #else
            // この SDK (Xcode 26) には LanguageModel プロトコルが無く、採点役のモデルを選べないため、採点しない
            return .failure(QualityCheckGradingError(description: "この SDK では採点役のモデルを動かせない"))
        #endif
    }
#endif
