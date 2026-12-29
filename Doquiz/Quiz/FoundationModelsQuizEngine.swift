import CoreGraphics
import Foundation
import FoundationModels

/// 四択の問いを作る時に、端末内のモデルに指示する出力の形。モデルの出力を受け取る用途だけに使い、受け取った後は `Question` に入れる。
///
/// モデルは値を宣言の順に作る ( https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation )。
/// 根拠の引用を先に決めてから問いを作らせるため、`evidenceQuote` を先頭に置く。
@Generable(description: "本文から作った四択の問い")
nonisolated struct GeneratedChoiceQuestion {
    /// 模範の答えの根拠にした本文の一部。
    @Guide(description: "答えの根拠になる部分を、本文から一字も変えずに抜き出した文")
    var evidenceQuote: String
    /// 問いの文。
    @Guide(description: "問いの文")
    var questionText: String
    /// 模範の答え (正しい選択肢)。
    @Guide(description: "正しい選択肢")
    var modelAnswer: String
    /// 誤りの選択肢。模範の答えと合わせて四択にする。
    @Guide(description: "誤りの選択肢", .count(3))
    var wrongChoices: [String]
}

/// 要約の正誤・穴埋め・記述の問いを作る時に、端末内のモデルに指示する出力の形。モデルの出力を受け取る用途だけに使い、受け取った後は `Question` に入れる。
///
/// 値の順の理由は `GeneratedChoiceQuestion` と同じ。
@Generable(description: "本文から作った問い")
nonisolated struct GeneratedQuestion {
    /// 模範の答えの根拠にした本文の一部。
    @Guide(description: "答えの根拠になる部分を、本文から一字も変えずに抜き出した文")
    var evidenceQuote: String
    /// 問いの文。要約の正誤では、正しいか誤りかを判断する要約の文。穴埋めでは、本文の 1 文の言葉 1 つを空欄にした文。
    // 「問いの文」だけだと、要約の正誤でも質問文が、穴埋めでも空欄の無い質問文が返ることを、2026-12-02 に品質チェックで観測したため
    // (issue https://github.com/bannzai/doquiz/issues/146 )
    @Guide(description: "問いの文。要約の正誤では、疑問文でなく本文を要約した平叙文。穴埋めでは、本文の 1 文をそのまま写し、言葉 1 つだけを「＿＿」にした文")
    var questionText: String
    /// 模範の答え。
    @Guide(description: "模範の答え")
    var modelAnswer: String
}

/// 要約の正誤で、本文と食い違う文を出すとアプリが決めた時 (`SummaryStatementTruth.contradicting`) に、モデルに指示する出力の形。
/// モデルの出力を受け取る用途だけに使い、受け取った後は `contradictingStatement` を問いの文にして `Question` に入れる (`matchingStatement` は使わない)。
///
/// 本文と合っている文を先に書かせてから 1 点だけ変えさせるため、`matchingStatement` を `contradictingStatement` の前に置く
/// (モデルは値を宣言の順に作る。`GeneratedChoiceQuestion` と同じ出典。この形にした理由は `makeSummaryStatementRequest`)。
@Generable(description: "本文と食い違う要約の文")
nonisolated struct GeneratedContradictingSummary {
    /// 文の根拠にした本文の一部。
    @Guide(description: "文の根拠になる部分を、本文から一字も変えずに抜き出した文")
    var evidenceQuote: String
    /// 本文と合っている要約の文。食い違う文を作る元にする。
    @Guide(description: "抜き出した部分が述べていることを、短い別の言葉で言い換えた、本文と合っている平叙文")
    var matchingStatement: String
    /// 本文と食い違う要約の文。問いの文にする。
    @Guide(description: "matchingStatement の中の大事な点を 1 つだけ、本文と反対のことか、本文と違うことに変えた平叙文")
    var contradictingStatement: String
}

/// 穴埋めと記述の答えを判定する時に、端末内のモデルに指示する出力の形 (候補が `contradictionCheck` の時だけ使う)。受け取った後は、2 つの値から合っているかを決める。
///
/// 逆か否定かを先に答えさせるため、`contradictsModelAnswer` を先に置く (モデルは値を宣言の順に作る。`GeneratedJudgement` と同じ)。
@Generable(description: "利用者の答えの判定")
nonisolated struct GeneratedContradictionJudgement {
    /// 利用者の答えが、模範の答えと逆のことか、模範の答えを否定したことを述べているか。
    @Guide(description: "利用者の答えが、模範の答えと逆のこと (多いと少ない、残りやすいと残りにくい等) か、模範の答えを否定したことを述べていれば true")
    var contradictsModelAnswer: Bool
    /// 利用者の答えが模範の答えと同じ意味か。
    @Guide(description: "利用者の答えが模範の答えと同じ意味なら true。表記や言い回しの違いは同じ意味として扱う")
    var isSameMeaning: Bool
}

/// 穴埋めと記述の答えを判定する時に、端末内のモデルに指示する出力の形 (候補が `pointsBeforeVerdict` 系の時だけ使う)。モデルの出力を受け取る用途だけに使い、受け取った後は `isCorrect` だけを使う。
///
/// モデルは値を宣言の順に作る (`GeneratedChoiceQuestion` と同じ出典)。要点を先に書かせてから判定させるため、`isCorrect` を最後に置く。
@Generable(description: "利用者の答えの判定")
nonisolated struct GeneratedJudgement {
    /// 模範の答えが述べている要点。
    @Guide(description: "模範の答えが述べている要点を、短く書いた文")
    var modelAnswerPoint: String
    /// 利用者の答えが述べている要点。
    @Guide(description: "利用者の答えが述べている要点を、短く書いた文。答えが空か意味の無い文字の並びなら「なし」")
    var answerPoint: String
    /// 利用者の答えが模範の答えの要点を全部、同じ向きで述べているか。
    @Guide(description: "利用者の答えの要点が、模範の答えの要点と全部同じで、向き (肯定と否定・増減・大小) も同じなら true")
    var isCorrect: Bool
}

/// 穴埋めと記述の答えを判定する時に、端末内のモデルに指示する出力の形 (候補が `pointsBeforeVerdictWithParaphraseExamples` の時だけ使う)。
/// 受け取った後は `isCorrect` だけを使う。要点を先に書かせてから判定させるため、`isCorrect` を最後に置く (`GeneratedJudgement` と同じ)。
@Generable(description: "利用者の答えの判定")
nonisolated struct GeneratedParaphraseAwareJudgement {
    /// 模範の答えが述べている要点。
    @Guide(description: "模範の答えが述べている要点を、短く書いた文")
    var modelAnswerPoint: String
    /// 利用者の答えが述べている要点。
    @Guide(description: "利用者の答えが述べている要点を、短く書いた文。答えが空か意味の無い文字の並びなら「なし」")
    var answerPoint: String
    /// 利用者の答えの要点が、模範の答えの要点と同じ内容で、向きが反対でないか。
    @Guide(description: "利用者の答えの要点が模範の答えの要点と同じ内容で、向き (肯定と否定・増減・大小) が反対でなければ true。言葉が違うだけなら true")
    var isCorrect: Bool
}

/// 端末内のモデルが 1 回の呼び出し (問い 1 問・判定 1 回) で出力するトークンの数の上限。
///
/// 出力が止まらなくなった 1 回を、モデルが一度に扱える量を使い切る前に打ち切るため。時間でなく出力の量にするのは、機種や混み具合で速さが変わっても、普段の問いを打ち切らないため。
// 普段の出力の実測は、QualityCheckReviews/ の端末内のモデルの出力 6,033 件 (失敗を除く) のうち文字数の多い 40 件が最大 687 トークン・真ん中の 5 件が 87〜114 トークン、
// 判定が 20 回で最大 87 トークン (2026-12-29 に、macOS の端末内のモデルで数えた)。最大の約 1.5 倍を空けて、普段の出力を打ち切らない値にする
nonisolated let onDeviceMaximumResponseTokens = 1024

/// モデル `quizGenerationModel` の 1 回の呼び出しに渡す、出力のトークンの数の上限を返す。端末内のモデルのほかは nil (上限を渡さない)。
///
/// ほかのモデルに渡さないのは、出力が止まらなくなった記録があるのが端末内のモデルだけのため (issue https://github.com/bannzai/doquiz/issues/281 )。
nonisolated func quizMaximumResponseTokens(quizGenerationModel: QuizGenerationModel) -> Int? {
    quizGenerationModel == .onDevice ? onDeviceMaximumResponseTokens : nil
}

/// モデルの出力が上限 (`quizMaximumResponseTokens`) に届いたため、その出力を使わずに失敗にしたことを表すエラー。
nonisolated struct QuizResponseTokenLimitError: Error, CustomStringConvertible {
    /// クイズの画面の失敗の案内に、失敗の理由として出す文。
    var description: String {
        "端末内のモデルの応答が終わらないため\n途中で止めました"
    }
}

/// `languageModelSession` でモデルを 1 回呼び、`prompt` への出力を `Content` の形で返す。
///
/// `maximumResponseTokens` は出力のトークンの数の上限 (nil は上限なし)。出力が上限に届いた時は、`Content` の形で受け取れても `QuizResponseTokenLimitError` を投げる
/// (上限で切れた出力は、途中までの文や足りない選択肢のまま受け取れることがあるため。端末内のモデルに上限 80 を渡すと、3 つと指定した誤りの選択肢が 2 つで返った)。
/// iOS 26 の SDK でのビルドだけは、上限に届いたかを確かめずに受け取った出力を返す (下の `#else`)。
/// 上限で切れて `Content` の形にならなかった時も同じエラーを投げる (元のエラーは、切れた出力の全文を含み、クイズの画面の案内に出てしまうため)。
/// 上限に届く前にモデルが出力を返せなかった時は、そのエラーを投げる。
/// 冪等ではない: 呼ぶたびにモデルの出力が変わる。
func respondWithinTokenLimit<Content: Generable>(
    languageModelSession: LanguageModelSession,
    prompt: Prompt,
    generating: Content.Type,
    maximumResponseTokens: Int?
) async throws -> Content {
    #if compiler(>=6.4)
        // セッションの出力のトークンの数は、前の呼び出しの分も足した数のため、この呼び出しの前の数を引いて比べる
        let previousOutputTokenCount = languageModelSession.usage.output.totalTokenCount
        let result: Result<Content, any Error>
        do {
            result = .success(
                try await languageModelSession.respond(
                    to: prompt,
                    generating: generating,
                    options: GenerationOptions(maximumResponseTokens: maximumResponseTokens)
                ).content
            )
        } catch {
            result = .failure(error)
        }
        if let maximumResponseTokens, languageModelSession.usage.output.totalTokenCount - previousOutputTokenCount >= maximumResponseTokens {
            throw QuizResponseTokenLimitError()
        }
        return try result.get()
    #else
        // この SDK (iOS 26) のセッションには出力のトークンの数 (usage) が無く、確かめられない。この SDK でビルドするのは CodeQL の解析 (.github/workflows/codeql.yml) だけで、配らない
        return try await languageModelSession.respond(
            to: prompt,
            generating: generating,
            options: GenerationOptions(maximumResponseTokens: maximumResponseTokens)
        ).content
    #endif
}

/// `FoundationModelsQuizEngine.availability` が返す値。`quizGenerationModel` か `fallbackQuizGenerationModels` のどれかが端末内のモデルの時は
/// `onDeviceAvailability` (端末内のモデルが使えるか) を、ほかの時は `.available` を返す (理由は `FoundationModelsQuizEngine.availability`)。
nonisolated func quizEngineAvailability(
    quizGenerationModel: QuizGenerationModel,
    fallbackQuizGenerationModels: [QuizGenerationModel],
    onDeviceAvailability: SystemLanguageModel.Availability
) -> SystemLanguageModel.Availability {
    ([quizGenerationModel] + fallbackQuizGenerationModels).contains(.onDevice) ? onDeviceAvailability : .available
}

/// Foundation Models のモデルで問いを作り、回答を判定する、実物の `QuizEngine`。
///
/// 配るビルドは、本文の文字列を、Claude Haiku・PCC・端末内のモデルの順に使えるものへ渡して作る
/// (`quizGenerationSelection`。`documents/adr/0005-use-claude-haiku-in-released-build.md`)。
/// 開発用のビルドでは、開発者メニューで選んだ入力とモデル (`quizGenerationSelection`) で作る。
/// PCC では Apple の、OpenAI では OpenAI の、Gemini では Google の、Claude では Anthropic のサーバーへ、本文か画像が送られる。
/// GitHub Actions の iOS Simulator で実物のモデルが動くかは確かめておらず、自動テストでは動かさない (`documents/adr/0001-verify-on-external-machines.md`)。
struct FoundationModelsQuizEngine: QuizEngine {
    /// 問いを作る時にモデルに渡す入力。既定は配るビルドと同じ本文の文字列 (品質チェックとテストが入力を選ばずに作る時に、配るビルドと同じ入力にするため)。
    var quizGenerationInput = QuizGenerationInput.pageText
    /// 問いを作り、穴埋めと記述の答えを判定するモデル。既定は端末内のモデル (開発者メニューで選んでいない時の作り方と同じにするため)。
    var quizGenerationModel = QuizGenerationModel.onDevice
    /// `quizGenerationModel` が上限・通信などで失敗した時 (`isModelServiceFailure`) に、問い 1 問・判定 1 回を作り直すモデル。使う順に並べる
    /// (`quizGenerationSelection` の `fallbackModels`。作り直さない時は空)。
    /// 問いを作り直すのは本文の文字列の入力の時だけ (作り直すモデルを持つのは本文の文字列だけを使う配るビルドのため、ページの画像の入力では使わない)。
    /// 既定値を置かない (配るビルドの画面が渡し忘れると、Claude や PCC が上限・通信で失敗した時に作り直さないビルドになり、テストが DEBUG で動くため気づけないので、
    /// Release のビルドのコンパイルで落とす)。
    let fallbackQuizGenerationModels: [QuizGenerationModel]
    /// 今回の読書のページの画像。読んだ順で、`makeQuestions` の `currentReadingPageTexts` と同じ数・同じ順にする。
    /// 画像の入力の時だけ使う。メモリの中にだけ置き、保存データに書かない。既定は空 (画像の入力を選ばない配るビルドは画像を持たないため)。
    var currentReadingPageImages: [CGImage] = []
    /// OpenAI か Gemini を選んだ時に使う、保存してある API キー。既定は nil (配るビルドと Claude は API キーを使わないため)。
    var apiKey: String?
    /// 問いを作るモデルへの指示の文の候補。既定は配るビルドの候補 (配るビルドはこの値を渡さずに作るため)。
    var questionPromptCandidate = releasedQuestionPromptCandidate
    /// 答えを判定するモデルへの指示の文の候補。既定は配るビルドの候補 (配るビルドはこの値を渡さずに作るため)。
    var judgementPromptCandidate = releasedJudgementPromptCandidate
    /// 問い 1 問ごとの結果 (通った・捨てた・失敗した) を受け取る。品質チェックの報告に出すため。
    /// 既定は何もしない (配るビルドと開発者メニューの画面は、問いごとの結果を出さないため)。
    var recordQuestionAttempt: (QuestionAttempt) -> Void = { _ in }
    /// 端末内のモデルが 1 回に受け取れる量 (本文を分ける文字数を決める `pageTextCharacterLimit` に渡す)。
    /// 既定は実物の端末内のモデルの値。CI の Simulator では値が決まらないため、テストが本文の文字列の入力をエンジンを通して確かめる時に差し替える。
    var onDeviceContextSize: () -> Int = { SystemLanguageModel.default.contextSize }
    #if compiler(>=6.4)
        /// モデルの種類と API キーから、問いを作り判定する Foundation Models のモデルを返す。
        /// 既定は実物のモデル (`quizLanguageModel`)。テストが偽のモデルに差し替え、作り直しの配線をエンジンを通して確かめるために置く。
        var languageModelForQuizGenerationModel: (QuizGenerationModel, String?) -> any LanguageModel = { quizGenerationModel, apiKey in
            quizLanguageModel(quizGenerationModel: quizGenerationModel, apiKey: apiKey)
        }
        /// 本文の文字列から問い 1 問を作るたびに、そのために作ったセッションを、モデルを呼ぶ前に受け取る。
        /// 品質チェックが、問い 1 問に使ったトークンの数 (`LanguageModelSession.usage`) を読んで費用を求めるため。
        /// 既定は何もしない (配るビルドと開発者メニューの画面は、トークンの数を読まないため)。
        var receiveQuestionLanguageModelSession: (LanguageModelSession) -> Void = { _ in }
    #endif

    /// 端末内のモデルを選んでいる時と、作り直すモデルに端末内のモデルがある時 (配るビルドで Claude か PCC を使う時) は、端末内のモデルが使えるか
    /// ( https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models )。
    ///
    /// ほかの時は使えると返す。この値は「読書を始める」を押せるかを決めるためのもので、開発者メニューで選んだほかのモデルは端末内のモデルを使わず、
    /// 使えない時 (API キーが無い・PCC が使えない) は問いを作る時の失敗としてクイズの画面に出すため。
    var availability: SystemLanguageModel.Availability {
        quizEngineAvailability(
            quizGenerationModel: quizGenerationModel,
            fallbackQuizGenerationModels: fallbackQuizGenerationModels,
            onDeviceAvailability: SystemLanguageModel.default.availability
        )
    }

    /// 開発者メニューのあるビルドだけ、問いを作った入力とモデルの組み合わせの文を返す。配るビルドでは nil (選べる組み合わせが 1 つしか無いため)。
    var quizGenerationLabelText: String? {
        hasDeveloperMenu
            ? quizGenerationLabel(quizGenerationInput: quizGenerationInput, quizGenerationModel: quizGenerationModel)
            : nil
    }

    /// 選んだ入力とモデルで、問い 1 問ごとに新しいセッションでモデルを 1 回呼んで問いを作り、`questionRejectionReason` が捨てなかった問いだけを返す。
    ///
    /// 冪等ではない: 呼ぶたびにモデルの出力・問いの `id`・四択の選択肢の順が変わる。
    /// 本文の文字列の入力は `makePageTextQuestions`、ページの画像の入力は `makePageImageQuestions` と同じ扱いにする。
    func makeQuestions(
        currentReadingPageTexts: [String],
        previousReadingPageTexts: [String],
        questionKinds: [QuestionKind],
        questionGuidance: String?
    ) async throws -> [Question] {
        #if compiler(>=6.4)
            switch quizGenerationInput {
            case .pageText:
                return try await makePageTextQuestions(
                    quizGenerationModel: quizGenerationModel,
                    fallbackQuizGenerationModels: fallbackQuizGenerationModels,
                    makeLanguageModelSession: { quizGenerationModel in
                        let languageModelSession = makeLanguageModelSession(
                            languageModel: languageModelForQuizGenerationModel(quizGenerationModel, apiKey),
                            instructions: questionInstructions(questionPromptCandidate: questionPromptCandidate)
                        )
                        receiveQuestionLanguageModelSession(languageModelSession)
                        return languageModelSession
                    },
                    currentReadingPageTexts: currentReadingPageTexts,
                    previousReadingPageTexts: previousReadingPageTexts,
                    questionKinds: questionKinds,
                    questionGuidance: questionGuidance,
                    questionPromptCandidate: questionPromptCandidate,
                    characterLimit: try pageTextCharacterLimit(
                        onDeviceContextSize: onDeviceContextSize(),
                        quizGenerationModel: quizGenerationModel
                    ),
                    recordQuestionAttempt: recordQuestionAttempt
                )
            case .pageImage:
                let languageModel = languageModelForQuizGenerationModel(quizGenerationModel, apiKey)
                return try await makePageImageQuestions(
                    quizGenerationModel: quizGenerationModel,
                    makeLanguageModelSession: {
                        makeLanguageModelSession(
                            languageModel: languageModel,
                            instructions: questionInstructions(questionPromptCandidate: questionPromptCandidate)
                        )
                    },
                    acceptsImages: languageModel.capabilities.contains(.vision),
                    currentReadingPageTexts: currentReadingPageTexts,
                    currentReadingPageImages: currentReadingPageImages,
                    questionKinds: questionKinds,
                    questionGuidance: questionGuidance,
                    questionPromptCandidate: questionPromptCandidate,
                    recordQuestionAttempt: recordQuestionAttempt
                )
            }
        #else
            guard quizGenerationInput == .pageText, quizGenerationModel == .onDevice else {
                throw QuizGenerationUnavailableError(reason: quizGenerationNotInSDKReason)
            }
            return try await makePageTextQuestions(
                quizGenerationModel: quizGenerationModel,
                makeLanguageModelSession: { _ in
                    LanguageModelSession(instructions: questionInstructions(questionPromptCandidate: questionPromptCandidate))
                },
                currentReadingPageTexts: currentReadingPageTexts,
                previousReadingPageTexts: previousReadingPageTexts,
                questionKinds: questionKinds,
                questionGuidance: questionGuidance,
                questionPromptCandidate: questionPromptCandidate,
                characterLimit: try pageTextCharacterLimit(
                    onDeviceContextSize: onDeviceContextSize(),
                    quizGenerationModel: quizGenerationModel
                ),
                recordQuestionAttempt: recordQuestionAttempt
            )
        #endif
    }

    /// 選んだモデルの新しいセッションで、`answerText` が `question` の模範の答えと同じ意味かを判定して返す。
    ///
    /// 判定する時の `quizGenerationModel` で判定する。開発者メニューと品質チェックでは問いを作ったのと同じ組み合わせになる (作り方を比べる時に、判定のモデルの違いを混ぜないため)。
    /// 配るビルドでは、問いを作り直したモデルを保存しないため、作り直した問いも判定する時のモデルで判定する (`documents/DIRECTION.md` の 2026-12-16 の行)。
    /// 入力は選んだ入力に関わらず文字列にする (答えは文のため)。
    /// `quizGenerationModel` が上限・通信などで失敗した時は、`fallbackQuizGenerationModels` のモデルで順に判定し直す。
    /// 判定のしかたは `judgeFallingBackOnGuardrailViolation` と `judgeAnswer` に従う (安全の検査で判定を返せなかった時に別の候補で判定し直す場合と、答えの形が合わずにモデルを呼ばず合っていないとする場合がある)。
    /// 冪等ではない: 同じ答えでも、モデルが違う判定を返すことがある。判定し直しても (別の候補・別のモデルで) モデルが判定を返せなかった時は、そのエラーを投げる。
    func judgeWithModel(question: Question, answerText: String) async throws -> Bool {
        #if compiler(>=6.4)
            try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: judgementPromptCandidate) { judgedPromptCandidate in
                try await respondFallingBackOnModelServiceFailure(
                    quizGenerationModel: quizGenerationModel,
                    fallbackQuizGenerationModels: fallbackQuizGenerationModels,
                    makeLanguageModelSession: { quizGenerationModel in
                        makeLanguageModelSession(
                            languageModel: languageModelForQuizGenerationModel(quizGenerationModel, apiKey),
                            instructions: judgementInstructions(judgementPromptCandidate: judgedPromptCandidate)
                        )
                    }
                ) { languageModelSession, respondingQuizGenerationModel in
                    try await judgeAnswer(
                        languageModelSession: languageModelSession,
                        question: question,
                        answerText: answerText,
                        judgementPromptCandidate: judgedPromptCandidate,
                        maximumResponseTokens: quizMaximumResponseTokens(quizGenerationModel: respondingQuizGenerationModel)
                    )
                }
            }
        #else
            guard quizGenerationModel == .onDevice else {
                throw QuizGenerationUnavailableError(reason: quizGenerationNotInSDKReason)
            }
            return try await judgeFallingBackOnGuardrailViolation(judgementPromptCandidate: judgementPromptCandidate) { judgedPromptCandidate in
                try await judgeAnswer(
                    languageModelSession: LanguageModelSession(instructions: judgementInstructions(judgementPromptCandidate: judgedPromptCandidate)),
                    question: question,
                    answerText: answerText,
                    judgementPromptCandidate: judgedPromptCandidate,
                    maximumResponseTokens: quizMaximumResponseTokens(quizGenerationModel: quizGenerationModel)
                )
            }
        #endif
    }
}

/// 1 回に渡す本文の文字数の上限を返す。どのモデルでも、端末内のモデルが一度に受け取れる量 (トークン数) `onDeviceContextSize` の半分にする
/// (モデルを替えても本文の分け方を変えず、同じ読書で作り方を比べられるようにするため)。
///
/// 日本語は 1 トークンがおよそ 1 文字で、受け取れる量には依頼の文・出力の形の指定・モデルの出力も含まれるため
/// ( https://developer.apple.com/documentation/foundationmodels/managing-the-context-window )、残りの半分をそれらに空ける。
/// 半分で足りるかは実機で確かめていない。
///
/// 端末内のモデルのほか (`quizGenerationModel` が PCC・OpenAI・Gemini・Claude) を選んでいて上限が 0 以下になる時 (端末内のモデルが量を返さない端末) は、
/// 問いが 1 問も決まらずに空の結果を返してしまうため、`QuizGenerationUnavailableError` を投げて失敗としてクイズの画面に出す。
/// 端末内のモデルを選んでいる時は投げない (端末内のモデルが使えない時は読書を始められず、配るビルドの振る舞いを変えないため)。
func pageTextCharacterLimit(onDeviceContextSize: Int, quizGenerationModel: QuizGenerationModel) throws -> Int {
    guard quizGenerationModel == .onDevice || onDeviceContextSize / 2 > 0 else {
        throw QuizGenerationUnavailableError(reason: "本文を分ける文字数を決められない")
    }
    return onDeviceContextSize / 2
}

#if !compiler(>=6.4)
    /// この SDK (iOS 26) でビルドしたアプリで、端末内のモデルに本文の文字列を渡すほかの組み合わせを選んだ時の、作れない理由。
    private let quizGenerationNotInSDKReason = "この SDK では使えない"
#endif

/// `planQuestions` が決めた問い 1 問ごとに、`makeLanguageModelSession` が返す、モデル `quizGenerationModel` の新しいセッションでモデルを 1 回呼んで、本文の文字列から問いを作る。
///
/// `fallbackQuizGenerationModels` は、1 問のセッションが上限・通信などで失敗した時に、その 1 問を作り直すモデル。使う順に並べる
/// (`respondFallingBackOnModelServiceFailure`。空の時は作り直さない)。
/// `chooseSummaryStatementTruth` は、要約の正誤で候補が `decidesSummaryStatementTruth` の時に、問い 1 問ごとに文の向きを選ぶ (`plannedSummaryStatementTruth`)。
/// 選ぶのは作り直しの前の 1 回だけで、モデルが失敗して作り直す時も同じ向きで頼む。
/// `characterLimit` は 1 回に渡す本文の文字数の上限 (`planQuestions` に渡す)。`recordQuestionAttempt` は `collectAcceptableQuestions` に渡す。そのほかの引数は `QuizEngine.makeQuestions` と同じ。
/// 1 問のセッションが失敗した時と、作った問いが検査で捨てられた時の扱いは `collectAcceptableQuestions` と同じ。
/// 冪等ではない (理由は `FoundationModelsQuizEngine.makeQuestions` と同じ)。
func makePageTextQuestions(
    quizGenerationModel: QuizGenerationModel,
    // 既定で作り直さないのは、開発者メニューで選んだモデルと品質チェックは、選んだモデルの失敗をそのまま出すため
    fallbackQuizGenerationModels: [QuizGenerationModel] = [],
    makeLanguageModelSession: (QuizGenerationModel) -> LanguageModelSession,
    currentReadingPageTexts: [String],
    previousReadingPageTexts: [String],
    questionKinds: [QuestionKind],
    questionGuidance: String?,
    questionPromptCandidate: QuestionPromptCandidate,
    // 既定で乱数なのは、配るビルドと同じ選び方を既定にし、選び方を決めて確かめるテストだけが差し替えるため
    chooseSummaryStatementTruth: () -> SummaryStatementTruth = randomSummaryStatementTruth,
    characterLimit: Int,
    // 既定で何もしない理由は `collectAcceptableQuestions` の同じ引数と同じ
    recordQuestionAttempt: (QuestionAttempt) -> Void = { _ in }
) async throws -> [Question] {
    try await collectAcceptableQuestions(
        questionPlans: planQuestions(
            currentReadingPageTexts: currentReadingPageTexts,
            previousReadingPageTexts: previousReadingPageTexts,
            questionKinds: questionKinds,
            characterLimit: characterLimit
        ),
        selectedQuestionKinds: questionKinds,
        makeQuestion: { _, questionPlan in
            let summaryStatementTruth = plannedSummaryStatementTruth(
                questionKind: questionPlan.questionKind,
                questionPromptCandidate: questionPromptCandidate,
                chooseSummaryStatementTruth: chooseSummaryStatementTruth
            )
            return try await respondFallingBackOnModelServiceFailure(
                quizGenerationModel: quizGenerationModel,
                fallbackQuizGenerationModels: fallbackQuizGenerationModels,
                makeLanguageModelSession: makeLanguageModelSession
            ) { languageModelSession, respondingQuizGenerationModel in
                try await makeQuestion(
                    languageModelSession: languageModelSession,
                    questionKind: questionPlan.questionKind,
                    summaryStatementTruth: summaryStatementTruth,
                    prompt: Prompt(
                        makeQuestionPrompt(
                            questionKind: questionPlan.questionKind,
                            currentReadingText: questionPlan.currentReadingText,
                            previousReadingText: questionPlan.previousReadingText,
                            questionGuidance: questionGuidance,
                            questionPromptCandidate: questionPromptCandidate,
                            summaryStatementTruth: summaryStatementTruth
                        )
                    ),
                    maximumResponseTokens: quizMaximumResponseTokens(quizGenerationModel: respondingQuizGenerationModel)
                )
            }
        },
        recordQuestionAttempt: recordQuestionAttempt
    )
}

#if compiler(>=6.4)
    /// `planPageImageQuestions` が決めた問い 1 問ごとに、`makeLanguageModelSession` が返す新しいセッションでモデルを 1 回呼んで、ページの画像 1 枚から問いを作る。
    ///
    /// - `quizGenerationModel` は、`makeLanguageModelSession` が返すセッションのモデル。出力の上限 (`quizMaximumResponseTokens`) を決めるために使う
    /// - `acceptsImages` はモデルが画像を受け付けると宣言しているか。false の時はモデルを呼ばずに `QuizGenerationUnavailableError` を投げる
    ///   (画像を受け付けないモデルに、ほかの入力へ黙って切り替えて作ると、どの組み合わせで作った問いかが表示と違うため)
    /// - `currentReadingPageImages` は今回の読書のページの画像で、`currentReadingPageTexts` と同じ数・同じ順。数が違う時はモデルを呼ばずに
    ///   `QuizPageImageCountMismatchError` を投げる
    /// - 作った問いの検査 (`questionRejectionReason`) は、モデルに渡した画像のページの本文 (OCR で読み取った文字列) で行う。前の読書は渡さない (前の読書の画像は持っていないため)
    /// - 1 問のセッションが失敗した時と、作った問いが検査で捨てられた時の扱いは `collectAcceptableQuestions` と同じ。`recordQuestionAttempt` は同じ関数に渡す
    /// - 要約の正誤の文の向きは、本文の文字列の入力 (`makePageTextQuestions`) と同じく `chooseSummaryStatementTruth` で選ぶ
    ///
    /// 冪等ではない (理由は `FoundationModelsQuizEngine.makeQuestions` と同じ)。
    func makePageImageQuestions(
        quizGenerationModel: QuizGenerationModel,
        makeLanguageModelSession: () -> LanguageModelSession,
        acceptsImages: Bool,
        currentReadingPageTexts: [String],
        currentReadingPageImages: [CGImage],
        questionKinds: [QuestionKind],
        questionGuidance: String?,
        questionPromptCandidate: QuestionPromptCandidate,
        // 既定で乱数な理由は `makePageTextQuestions` の同じ引数と同じ
        chooseSummaryStatementTruth: () -> SummaryStatementTruth = randomSummaryStatementTruth,
        // 既定で何もしない理由は `collectAcceptableQuestions` の同じ引数と同じ
        recordQuestionAttempt: (QuestionAttempt) -> Void = { _ in }
    ) async throws -> [Question] {
        guard acceptsImages else {
            throw QuizGenerationUnavailableError(reason: imagesNotAcceptedReason)
        }
        guard currentReadingPageImages.count == currentReadingPageTexts.count else {
            throw QuizPageImageCountMismatchError(
                pageTextCount: currentReadingPageTexts.count,
                pageImageCount: currentReadingPageImages.count
            )
        }
        let pageImageQuestionPlans = planPageImageQuestions(currentReadingPageTexts: currentReadingPageTexts, questionKinds: questionKinds)
        return try await collectAcceptableQuestions(
            questionPlans: pageImageQuestionPlans.map { pageImageQuestionPlan in
                (
                    questionKind: pageImageQuestionPlan.questionKind,
                    currentReadingText: currentReadingPageTexts[pageImageQuestionPlan.pageIndex],
                    previousReadingText: ""
                )
            },
            selectedQuestionKinds: questionKinds,
            makeQuestion: { questionPlanIndex, questionPlan in
                let summaryStatementTruth = plannedSummaryStatementTruth(
                    questionKind: questionPlan.questionKind,
                    questionPromptCandidate: questionPromptCandidate,
                    chooseSummaryStatementTruth: chooseSummaryStatementTruth
                )
                return try await makeQuestion(
                    languageModelSession: makeLanguageModelSession(),
                    questionKind: questionPlan.questionKind,
                    summaryStatementTruth: summaryStatementTruth,
                    prompt: Prompt {
                        makePageImageQuestionPrompt(
                            questionKind: questionPlan.questionKind,
                            questionGuidance: questionGuidance,
                            questionPromptCandidate: questionPromptCandidate,
                            summaryStatementTruth: summaryStatementTruth
                        )
                        Attachment(currentReadingPageImages[pageImageQuestionPlans[questionPlanIndex].pageIndex])
                    },
                    maximumResponseTokens: quizMaximumResponseTokens(quizGenerationModel: quizGenerationModel)
                )
            },
            recordQuestionAttempt: recordQuestionAttempt
        )
    }
#endif

/// `languageModelSession` でモデルを 1 回呼び、`prompt` (依頼の文と、画像の入力の時はページの画像) から種類 `questionKind` の問い 1 問を作って返す。
///
/// `summaryStatementTruth` は、アプリが決めた要約の文の向き (`plannedSummaryStatementTruth`。`prompt` はこの向きで頼んだ文にする)。nil でない時は、模範の答えをモデルの出力でなく
/// 向きの答え (`SummaryStatementTruth.modelAnswer`) にし、食い違う文の時は `GeneratedContradictingSummary` で受け取って、食い違う文を問いの文にする。
/// `maximumResponseTokens` は出力の上限で、届いた時の扱いは `respondWithinTokenLimit` と同じ。
/// 冪等ではない (理由は `FoundationModelsQuizEngine.makeQuestions` と同じ)。モデルの出力から問いを組み立てる形は `assembleQuestion` と同じ。
/// モデルが出力を返せなかった時は、そのエラーを投げる。
func makeQuestion(
    languageModelSession: LanguageModelSession,
    questionKind: QuestionKind,
    summaryStatementTruth: SummaryStatementTruth?,
    prompt: Prompt,
    maximumResponseTokens: Int?
) async throws -> Question {
    switch questionKind {
    case .comprehension:
        let generatedChoiceQuestion = try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedChoiceQuestion.self, maximumResponseTokens: maximumResponseTokens
        )
        return assembleQuestion(
            questionKind: questionKind,
            questionText: generatedChoiceQuestion.questionText,
            modelAnswer: generatedChoiceQuestion.modelAnswer,
            wrongChoices: generatedChoiceQuestion.wrongChoices,
            evidenceQuote: generatedChoiceQuestion.evidenceQuote
        )
    case .summaryTrueFalse where summaryStatementTruth == .contradicting:
        let generatedContradictingSummary = try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedContradictingSummary.self, maximumResponseTokens: maximumResponseTokens
        )
        return assembleQuestion(
            questionKind: questionKind,
            questionText: generatedContradictingSummary.contradictingStatement,
            modelAnswer: SummaryStatementTruth.contradicting.modelAnswer,
            wrongChoices: [],
            evidenceQuote: generatedContradictingSummary.evidenceQuote
        )
    case .summaryTrueFalse, .fillInTheBlank, .written:
        let generatedQuestion = try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedQuestion.self, maximumResponseTokens: maximumResponseTokens
        )
        return assembleQuestion(
            questionKind: questionKind,
            questionText: generatedQuestion.questionText,
            modelAnswer: summaryStatementTruth?.modelAnswer ?? generatedQuestion.modelAnswer,
            wrongChoices: [],
            evidenceQuote: generatedQuestion.evidenceQuote
        )
    }
}

/// モデル `quizGenerationModel` の新しいセッション (`makeLanguageModelSession` が返す) で `respond` を呼んだ結果を返す。モデルが上限・通信などで失敗した時
/// (`isModelServiceFailure`) だけ、`fallbackQuizGenerationModels` の先頭のモデルから順に、新しいセッションで `respond` を呼び直した結果を返す
/// (配るビルドで、Claude か PCC の上限に当たった後と通信できない時も、残りのモデルで問いを作り判定するため。`documents/DIRECTION.md` の 2026-12-21 の行)。
/// `respond` には、セッションと、そのセッションのモデルを渡す (呼び直した時は呼び直すモデル)。
///
/// 呼び直すモデルが残っていない時と、ほかのエラー (安全の検査・中止など) の時は、呼び直さずにそのエラーを投げる。
/// 冪等ではない: 呼ぶたびにモデルの出力が変わる。
func respondFallingBackOnModelServiceFailure<Response>(
    quizGenerationModel: QuizGenerationModel,
    fallbackQuizGenerationModels: [QuizGenerationModel],
    makeLanguageModelSession: (QuizGenerationModel) -> LanguageModelSession,
    respond: (LanguageModelSession, QuizGenerationModel) async throws -> Response
) async throws -> Response {
    do {
        return try await respond(makeLanguageModelSession(quizGenerationModel), quizGenerationModel)
    } catch let error where isModelServiceFailure(error: error, quizGenerationModel: quizGenerationModel) {
        guard let nextQuizGenerationModel = fallbackQuizGenerationModels.first else {
            throw error
        }
        return try await respondFallingBackOnModelServiceFailure(
            quizGenerationModel: nextQuizGenerationModel,
            fallbackQuizGenerationModels: Array(fallbackQuizGenerationModels.dropFirst()),
            makeLanguageModelSession: makeLanguageModelSession,
            respond: respond
        )
    }
}

/// モデル `quizGenerationModel` が投げた `error` が、本文と関係なくそのモデルだけが使えない失敗 (上限・通信・認証・サービスの失敗) かを返す。
///
/// Claude は、`isPrivateCloudComputeServiceFailure` が見分ける形 (呼ぶ頻度の上限・混雑・時間切れ) に加えて、Foundation Models のエラー
/// (安全の検査・拒否・長すぎる本文・出力の形が合わない) と中止のほかを全部含める。ClaudeForFoundationModels は、圏外を `URLError`、App Attest の失敗を `ClaudeError`、
/// 残高不足・権限・サーバーの失敗を package の外から型を参照できない `APIError` のまま投げ、型を並べて見分けられないため
/// ( https://github.com/anthropics/ClaudeForFoundationModels の `ErrorMapper.swift` )。
nonisolated func isModelServiceFailure(error: any Error, quizGenerationModel: QuizGenerationModel) -> Bool {
    if isPrivateCloudComputeServiceFailure(error: error) {
        return true
    }
    #if compiler(>=6.4)
        switch quizGenerationModel {
        case .claudeHaiku, .claudeOpus:
            return
                !(error is LanguageModelError || error is LanguageModelSession.GenerationError || error is CancellationError
                || (error as? URLError)?.code == .cancelled)
        case .onDevice, .privateCloudCompute, .openAI, .gemini:
            return false
        }
    #else
        // この SDK (iOS 26) では Claude を呼べないため
        return false
    #endif
}

/// `error` が、PCC の利用の上限 (1 日の上限か、呼ぶ頻度の上限) か、PCC への通信・PCC のサービスの失敗かを返す。
///
/// 上限の見分け方は、品質チェックで PCC の上限に当たった時の error (bannzai-mbp-3 で `PrivateCloudComputeLanguageModel.Error.quotaLimitReached`。
/// https://github.com/bannzai/doquiz/pull/194 の commit 4618a3b) と同じ。通信・サービスの失敗 (`networkFailure`・`serviceUnavailable`・`LanguageModelError.timeout`) は、
/// 本文と関係なく PCC だけが使えない失敗のため、同じく端末内のモデルで作り直す対象にする。安全の検査・拒否など本文に関わる失敗は含めない。
nonisolated func isPrivateCloudComputeServiceFailure(error: any Error) -> Bool {
    #if compiler(>=6.4)
        if error is PrivateCloudComputeLanguageModel.Error {
            return true
        }
        if case .rateLimited? = error as? LanguageModelError {
            return true
        }
        // PCC の Error には時間切れの case が無く、PCC の時間切れが networkFailure とこの形のどちらで届くかは SDK の宣言から分からないため、こちらも見る
        if case .timeout? = error as? LanguageModelError {
            return true
        }
        // LanguageModelSession がモデルの error を包んで投げる時の、呼ぶ頻度の上限の形 (実物の PCC がどちらの形で投げるかは未確認のため両方を見る)
        if case .rateLimited? = error as? LanguageModelSession.GenerationError {
            return true
        }
        return false
    #else
        // この SDK (iOS 26) には PCC が無く、PCC の失敗は起きないため
        return false
    #endif
}

/// 判定のモデルが安全の検査で判定を返せなかった時に、判定し直す候補。
///
/// 品質チェックで、`pointsBeforeVerdictWithParaphraseExamples` が安全の検査に当たった見本 (関係の無い答えと意味の無い文字) を、
/// この候補は 2 台の Mac (macOS 27.0 と 27.2.1) で安全の検査に当たらずに合っていないとすることが多く、`original` はそれらを合っているとしたため
/// (数は issue https://github.com/bannzai/doquiz/issues/182 の Pull Request の本文)。
nonisolated let guardrailFallbackJudgementPromptCandidate = JudgementPromptCandidate.pointsBeforeVerdictWithSameMeaningExamples

/// 候補 `judgementPromptCandidate` で `judge` した結果を返す。モデルの安全の検査で判定を返せなかった時だけ、
/// `guardrailFallbackJudgementPromptCandidate` で `judge` し直した結果を返す (同じ答えでは安全の検査に何度も当たり、利用者が判定を受け取れないため)。
///
/// `original` (main の判定と比べる基準) と `guardrailFallbackJudgementPromptCandidate` そのものは判定し直さず、そのエラーを投げる。
/// 安全の検査以外のエラーと、判定し直しのエラーもそのまま投げる。
func judgeFallingBackOnGuardrailViolation(
    judgementPromptCandidate: JudgementPromptCandidate,
    judge: (JudgementPromptCandidate) async throws -> Bool
) async throws -> Bool {
    do {
        return try await judge(judgementPromptCandidate)
    } catch  where isGuardrailViolation(error: error) && ![.original, guardrailFallbackJudgementPromptCandidate].contains(judgementPromptCandidate) {
        return try await judge(guardrailFallbackJudgementPromptCandidate)
    }
}

/// `error` が、モデルの安全の検査で出力を返せなかったエラーかを返す。
///
/// macOS 27.0 と 27.2.1 の端末内のモデルは、安全の検査で `LanguageModelError.guardrailViolation` を投げた (品質チェックの見本で確かめた。文言は版で違う)。
func isGuardrailViolation(error: any Error) -> Bool {
    #if compiler(>=6.4)
        if case .guardrailViolation? = error as? LanguageModelError {
            return true
        }
        return false
    #else
        if case .guardrailViolation? = error as? LanguageModelSession.GenerationError {
            return true
        }
        return false
    #endif
}

/// `answerText` が `question` の模範の答えと同じ意味かを、候補 `judgementPromptCandidate` の形で判定して返す。
///
/// 候補が答えの形を先に確かめる (`checksAnswerFormBeforeModel`) 時に、答えの形が問いと合わない (`answerFormMismatch`) なら、モデルを呼ばずに false を返す。
/// それ以外は `languageModelSession` でモデルを 1 回呼んで判定する。`maximumResponseTokens` は出力の上限で、届いた時の扱いは `respondWithinTokenLimit` と同じ。
/// 冪等ではない: 同じ答えでも、モデルが違う判定を返すことがある。モデルが判定を返せなかった時は、そのエラーを投げる。
func judgeAnswer(
    languageModelSession: LanguageModelSession,
    question: Question,
    answerText: String,
    judgementPromptCandidate: JudgementPromptCandidate,
    maximumResponseTokens: Int?
) async throws -> Bool {
    guard !(judgementPromptCandidate.checksAnswerFormBeforeModel && answerFormMismatch(question: question, answerText: answerText)) else {
        return false
    }
    let prompt = Prompt(makeJudgementPrompt(question: question, answerText: answerText, judgementPromptCandidate: judgementPromptCandidate))
    switch judgementPromptCandidate {
    case .original, .listedMismatches, .listedMismatchesWithSameMeaningExamples:
        return try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: Bool.self, maximumResponseTokens: maximumResponseTokens
        )
    case .pointsBeforeVerdict, .pointsBeforeVerdictWithoutQuestionText, .pointsBeforeVerdictWithSameMeaningExamples:
        return try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedJudgement.self, maximumResponseTokens: maximumResponseTokens
        ).isCorrect
    case .contradictionCheck:
        let contradictionJudgement = try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedContradictionJudgement.self, maximumResponseTokens: maximumResponseTokens
        )
        return !contradictionJudgement.contradictsModelAnswer && contradictionJudgement.isSameMeaning
    case .pointsBeforeVerdictWithParaphraseExamples:
        return try await respondWithinTokenLimit(
            languageModelSession: languageModelSession, prompt: prompt, generating: GeneratedParaphraseAwareJudgement.self, maximumResponseTokens: maximumResponseTokens
        ).isCorrect
    }
}
