#if DEBUG
    import Foundation
    import FoundationModels

    /// 採点役のモデルが返す、問い 1 問の 4 つの項目の判定と理由。採点役のモデルの出力の形 (`@Generable`) のまま、報告の JSON にも書く (`QualityCheckQuestionGrade.verdict`)。
    @Generable(description: "読書の理解を確かめるクイズの問い 1 問の採点")
    nonisolated struct GeneratedQuestionGrade: Codable, Equatable {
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

        /// 4 つの項目のどれかが合っていないか。
        var hasProblem: Bool {
            !(answerableFromText && questionMatchesAnswerForm && modelAnswerIsCorrect && relatedToText)
        }
    }

    /// 採点役のモデル (`DoquizQualityCheck` の `gradeQuestion`) が、品質チェックで作った問い 1 問に付けた採点。
    ///
    /// 本文から答えられるか・問いと答えの形が合っているか・模範の答えが正しいか・本文と関係があるかを、問いの根拠に近い正解の本文のページと比べて付ける。
    /// 問いを作ったモデルと別のモデルの採点だけを合否に使う (`qualityCheckCriteriaResults`)。本文でない画面から作られたかと、文の形で決まる答えの形は規則で決める。
    nonisolated struct QualityCheckQuestionGrade: Codable, Equatable {
        /// 採点したモデル (`QuizGenerationModel` の生の値)。
        let graderModel: String
        /// 採点役のモデルが返した判定。
        let verdict: GeneratedQuestionGrade
    }

    /// 品質チェックの合格の基準に対する、問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) 1 つの結果。録画をまたいで合算する
    /// (1 回の読書の問いは本文の量で 4 問前後になり、録画 1 本ごとの割合では 1 問の違いで大きく動くため)。
    ///
    /// 基準の値と根拠は `documents/quality-check-macos.md` の「合格の基準」。
    nonisolated struct QualityCheckCriteriaResult: Codable, Equatable {
        /// 問いを作る時の入力。
        let quizGenerationInput: QuizGenerationInput
        /// 問いを作るモデル (`QualityCheckRun.quizGenerationModel`)。
        let quizGenerationModel: String
        /// 問いを作るモデルへの指示の文の候補 (`QualityCheckRun.questionPromptCandidate`)。
        /// 既定を配るビルドの候補にしているのは、候補を選べるようにする前の結果を作る処理とテストが、配るビルドの文で作っていたため。
        var questionPromptCandidate = releasedQuestionPromptCandidate
        /// 動かした録画の数 (飛ばした録画を除く)。
        let recordingCount: Int
        /// 問いが 0 問だった録画の数。
        let recordingWithoutQuestionCount: Int
        /// 作った問いの数 (検査を通った問い)。
        let questionCount: Int
        /// 本文でない画面から作られた問いの数 (`QualityCheckQuestion.evidenceQuoteIsOnlyInNonBodyText`)。
        let nonBodyQuestionCount: Int
        /// 根拠の引用が正解の本文に含まれる問いの数。合否に使わない参考の値 (文字認識の読み違いでも減るため)。
        let evidenceQuoteInCorrectTextCount: Int
        /// 問いを作ったモデルと別のモデルが採点できた問いの数。同じモデルの採点は数えない
        /// (端末内のモデルが自分の問いを採点すると、人が読んだ採点と合わなかったため。`documents/quality-check-macos.md` の「採点役のモデル」)。
        let gradedQuestionCount: Int
        /// 問いを作ったモデルと別のモデルが、4 つの項目のどれかが合っていないとした問いの数 (`GeneratedQuestionGrade.hasProblem`)。
        let gradedProblemQuestionCount: Int
        /// 採点に失敗した問いの数 (`QualityCheckQuestion.gradingError`)。
        let gradingErrorQuestionCount: Int
        /// 問いを作ったモデルと同じモデルでしか採点していない問いの数。採点役の既定 (OpenAI) で OpenAI の問いを採点した時に当たる。
        let sameModelGradedQuestionCount: Int
        /// 問いの文が答えの形と合わない問いの数 (`qualityCheckQuestionFormProblem`)。
        let formProblemQuestionCount: Int
        /// 検査で捨てた穴埋めでない問いのうち、問いの文が回りくどい基準 (`isVerboseQuestionText`) に当たる問いの数。合否には使わない
        /// (捨てた理由が `questionTextVerbose` の問いだけを数えると、回りくどさより先に確かめる理由 (根拠の引用が本文に無い等) で捨てた回りくどい問いを数えず、
        /// 基準に当たった問いの数より少なく出るため。PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで指摘された)
        /// (捨てた問いは利用者に出ないため。問いが減って 0 問の録画になった時は、基準 1 で不合格になる)。
        /// 既定を 0 にしているのは、この数を数える前の結果を作る処理とテストが、この検査の無い時の結果のため。
        var verboseQuestionCount = 0
        /// 基準を満たさなかった項目の説明。基準を全部満たした時は空。
        let failedCriteria: [String]
    }

    /// 採点役のモデルに渡す本文の、問いの根拠のページの前と後ろに足すページの数。
    ///
    /// 1 にした理由: 本文のページは 170 文字ほど (`scripts/make-sample-reading-aozora-books.py` の PAGE_CHARACTER_LIMIT) で、前後 1 ページずつの 3 ページ (約 510 文字) は、
    /// 端末内のモデルの文脈の大きさ (4096 トークン) に問いと指示を足しても収まり、根拠の前後の話の流れも含むため。
    let qualityCheckGradingNeighborPageCount = 1

    /// 採点役のモデルに渡す本文を返す。正解の本文のページ `bodyPageTexts` のうち、根拠の引用 `evidenceQuote` がある全部のページ
    /// (どのページにも無い時は、引用と同じ長さの部分との一致の度合いが最も高いページ。`qualityCheckQuoteMatchRate`) と、その前後 `qualityCheckGradingNeighborPageCount` ページを、
    /// 読む順に重ねずにつないだ文。
    /// 引用がある全部のページを渡すのは、同じ引用が複数のページにある時に、問いがどの箇所を使ったかを引用からは決められないため (PR #157 のレビューの指摘)。
    /// 引用のあるページだけに絞るのは、端末内のモデルの文脈に収まらないため。短い引用が全部のページにある時は、本文全部を返す。`bodyPageTexts` が空の時は空の文を返す。
    func qualityCheckGradingPassage(bodyPageTexts: [String], evidenceQuote: String) -> String {
        let quotedPageIndices = bodyPageTexts.indices.filter { isEvidenceQuoteInReadingText(evidenceQuote: evidenceQuote, readingText: bodyPageTexts[$0]) }
        return Set(
            (quotedPageIndices.isEmpty
                ? bodyPageTexts.indices.max(by: {
                    qualityCheckQuoteMatchRate(evidenceQuote: evidenceQuote, pageText: bodyPageTexts[$0])
                        < qualityCheckQuoteMatchRate(evidenceQuote: evidenceQuote, pageText: bodyPageTexts[$1])
                }).map { [$0] } ?? []  // ページが無い時は、渡すページも無い
                : quotedPageIndices)
                .flatMap { evidencePageIndex in
                    max(0, evidencePageIndex - qualityCheckGradingNeighborPageCount)...min(bodyPageTexts.count - 1, evidencePageIndex + qualityCheckGradingNeighborPageCount)
                }
        )
        .sorted()
        .map { bodyPageTexts[$0] }
        .joined(separator: "\n")
    }

    /// 問いの文・選択肢・模範の答えが、問いの種類の答えの形と合わない理由を返す。合っている時は nil。
    ///
    /// 規則にするのは、owner が実機で見た「問いと答えの選び方が合わない問い」と、品質チェックで本文から作った問いを読んで見つけた悪い問いの類型
    /// (`documents/quality-check-macos.md` の「問いを読んで良し悪しを付ける」。issue https://github.com/bannzai/doquiz/issues/186 ) のうち、問いと本文の文字だけで決まるもの。
    /// 見分け方は、アプリが問いを捨てる検査 (`questionRejectionReason`) と同じ関数を使う (品質チェックと検査で、同じ問いの形の判定が食い違わないようにするため):
    /// - 穴埋めでない問いの文に全角の空欄がある (`isQuestionTextBlankOutsideFillInTheBlank`) と、空欄に何を入れるかを答える形にならない
    /// - 四択・記述の問いの文が問いの形でない (`isQuestionTextNotQuestion`) と、何を聞かれているか分からない
    /// - 正誤の問いは、本文の要約の文を出して正しいか誤りかを選ばせる (`QuizPrompt.swift`)。文が疑問文 (`isInterrogativeSentence`) か、
    ///   答えを書くよう頼む文 (`isAnswerRequestSentence`。issue https://github.com/bannzai/doquiz/issues/185 ) だと、正しい・誤りで答えられない
    /// - 穴埋めの問いは、空欄を 1 つ含む文を出す (`QuizPrompt.swift`)。空欄 (`fillInTheBlankBlankCount`) が 1 つでないと、何を答えるかが決まらない。
    ///   模範の答えが区切りを含む (`isFillInTheBlankAnswerSeparated`) と、空欄に入るのが 1 語でない。
    ///   模範の答えが活用する言葉の形 (`isInflectedWord`) だと、ほかの言葉でも文が成り立つ。
    ///   模範の答えが 1 文字・ひらがなだけ・数 (`isMinorWord`) だと、文の要点を確かめられない
    /// - 四択で正解の選択肢だけが目立って長い (`isCorrectChoiceStandingOut`) と、本文を読まずに答えられる
    /// - 四択・穴埋め・記述で模範の答えが問いの文にある (`isModelAnswerInQuestionText`) と、本文を読まずに答えられる
    /// - 四択・記述の模範の答え (`isCopiedFromReadingText`) と要約の正誤の文 (`isSummaryCopiedFromReadingText`) が本文の写しだと、読んで分かったかを確かめられない
    /// - Parameters:
    ///   - questionKind: 問いの種類 (`QuestionKind` の生の値)
    ///   - questionText: 問いの文
    ///   - choices: 選択肢
    ///   - modelAnswer: 模範の答え
    ///   - readingText: 問いを作った本文 (録画から足したページの本文を続けたもの)。写しかを比べる
    func qualityCheckQuestionFormProblem(questionKind: String, questionText: String, choices: [String], modelAnswer: String, readingText: String) -> String? {
        guard let kind = QuestionKind(rawValue: questionKind) else {
            return nil
        }
        if isQuestionTextBlankOutsideFillInTheBlank(questionKind: kind, questionText: questionText) {
            return "穴埋めでない問いの文に空欄がある (空欄に何を入れるかを答える形にならない)"
        }
        if isQuestionTextNotQuestion(questionKind: kind, questionText: questionText) {
            return "四択・記述の問いの文が問いの形でない (何を聞かれているか分からない)"
        }
        return switch kind {
        case .summaryTrueFalse:
            if isInterrogativeSentence(text: questionText) {
                "正誤の問いの文が疑問文 (正しい・誤りで答えられない)"
            } else if isAnswerRequestSentence(text: questionText) {
                "正誤の問いの文が答えを書くよう頼む文 (正しい・誤りで答えられない)"
            } else {
                isSummaryCopiedFromReadingText(text: questionText, readingTexts: [readingText]) ? "正誤の問いの文が本文の写し" : nil
            }
        case .fillInTheBlank:
            if fillInTheBlankBlankCount(text: questionText) != 1 {
                "穴埋めの問いの文の空欄が 1 つでない"
            } else if isFillInTheBlankAnswerSeparated(modelAnswer: modelAnswer) {
                "穴埋めの模範の答えが 1 語でない"
            } else if isInflectedWord(text: modelAnswer) {
                "穴埋めの模範の答えが活用する言葉 (ほかの言葉でも文が成り立つ)"
            } else if isMinorWord(text: modelAnswer) {
                "穴埋めの模範の答えが 1 文字・ひらがなだけ・数 (文の要点でない)"
            } else {
                modelAnswerInQuestionTextProblem(questionText: questionText, modelAnswer: modelAnswer)
            }
        case .comprehension:
            if isCorrectChoiceStandingOut(choices: choices, modelAnswer: modelAnswer) {
                "四択の正解の選択肢だけが目立って長い"
            } else {
                copiedModelAnswerProblem(modelAnswer: modelAnswer, readingText: readingText) ?? modelAnswerInQuestionTextProblem(questionText: questionText, modelAnswer: modelAnswer)
            }
        case .written:
            copiedModelAnswerProblem(modelAnswer: modelAnswer, readingText: readingText) ?? modelAnswerInQuestionTextProblem(questionText: questionText, modelAnswer: modelAnswer)
        }
    }

    /// 模範の答え `modelAnswer` が本文 `readingText` の写しの時 (`isCopiedFromReadingText`) の、形が合わない理由を返す。写しでない時は nil。
    private func copiedModelAnswerProblem(modelAnswer: String, readingText: String) -> String? {
        isCopiedFromReadingText(text: modelAnswer, readingTexts: [readingText], characterCount: copiedModelAnswerCharacterCount) ? "模範の答えが本文の写し" : nil
    }

    /// 模範の答え `modelAnswer` が問いの文 `questionText` にある時 (`isModelAnswerInQuestionText`) の、形が合わない理由を返す。無い時は nil。
    private func modelAnswerInQuestionTextProblem(questionText: String, modelAnswer: String) -> String? {
        isModelAnswerInQuestionText(questionText: questionText, modelAnswer: modelAnswer) ? "模範の答えが問いの文に書いてある" : nil
    }

    /// 引用 `evidenceQuote` が、ページの文 `pageText` の中の引用と同じ長さの部分のどれかとどれだけ一致するかを、0 から 1 の値で返す
    /// (部分ごとの `sampleReadingMatchRate` の最も高い値)。
    ///
    /// ページの全文と比べないのは、短い引用とページ全文の一致の度合いが、内容よりページの短さで決まるため
    /// (全文と比べると、1 文字読み違えた引用で、引用の無い短いページを選んだ。PR #157 の総合レビューの指摘)。
    /// ページが引用より短い時はページの全文と比べる。
    func qualityCheckQuoteMatchRate(evidenceQuote: String, pageText: String) -> Double {
        let quoteCharacters = Array(sampleReadingComparedText(text: evidenceQuote))
        let pageCharacters = Array(sampleReadingComparedText(text: pageText))
        guard pageCharacters.count > quoteCharacters.count else {
            return sampleReadingMatchRate(text: evidenceQuote, correctText: pageText)
        }
        return (0...(pageCharacters.count - quoteCharacters.count))
            .map { start in
                sampleReadingMatchRate(text: String(quoteCharacters), correctText: String(pageCharacters[start..<(start + quoteCharacters.count)]))
            }
            .max() ?? 0  // 上の guard で部分は 1 つ以上あり、ここには来ない
    }

    /// 問いを作ったモデルと別のモデルの採点で、4 つの項目のどれかが合っていない問いの割合の上限。
    ///
    /// 0.2 にした理由: OpenAI の採点は agent が読んで付けた良し悪しと 30 問中 29 問、Gemini は 29 問中 25 問で一致し
    /// (2026-12-02 の実測。`documents/quality-check-macos.md` の「採点役のモデル」)、採点のぶれを 5 問に 1 問まで許す。
    /// 同じ実測で、今の問いの作り方は本文の文字列から作った問いの半分ほど (OpenAI で 26 問中 14 問) が合っていないとされた。
    let qualityCheckMaximumGradedProblemRate = 0.2

    /// 組み合わせの結果 `run` の、問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) を見分ける文を返す。
    func qualityCheckCombinationKey(run: QualityCheckRun) -> String {
        "\(run.quizGenerationInput.rawValue) × \(run.quizGenerationModel) × \(run.questionPromptCandidate.rawValue)"
    }

    /// `runs` を問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) ごとにまとめ、合格の基準に対する結果を、最初に出てきた順に返す。飛ばした組み合わせは含めない。
    ///
    /// 基準 (どれか 1 つでも満たさない時は不合格。理由は `documents/quality-check-macos.md` の「合格の基準」):
    /// 1. 問いが 0 問の録画が無い (読書を終えたのにクイズが出ない状態を見つけるため)
    /// 2. 本文でない画面から作られた問いが 0 問
    /// 3. 問いの文が答えの形と合わない問い (`qualityCheckQuestionFormProblem`) が 0 問
    /// 4. 採点に失敗した問いと、問いを作ったモデルと同じモデルでしか採点していない問いが 0 問 (別のモデルの採点を見ないまま合格にしないため)
    /// 5. 問いを作ったモデルと別のモデルの採点で、合っていない項目のある問いの割合が `qualityCheckMaximumGradedProblemRate` 以下
    ///
    /// 根拠の引用が正解の本文にある問いの数は、合否に使わず参考の値として返す。採点しなかった問い (偽のモデル) は 4 と 5 の数に入らない。
    func qualityCheckCriteriaResults(runs: [QualityCheckRun]) -> [QualityCheckCriteriaResult] {
        let checkedRuns = runs.filter { $0.status != .skipped }
        return checkedRuns.reduce(into: [String]()) { keys, run in
            let key = qualityCheckCombinationKey(run: run)
            if !keys.contains(key) {
                keys.append(key)
            }
        }
        .map { combinationKey in
            let combinationRuns = checkedRuns.filter { qualityCheckCombinationKey(run: $0) == combinationKey }
            let questions = combinationRuns.flatMap(\.questions)
            let recordingWithoutQuestionCount = combinationRuns.filter(\.questions.isEmpty).count
            let nonBodyQuestionCount = questions.filter(\.evidenceQuoteIsOnlyInNonBodyText).count
            let grades = combinationRuns.flatMap { run in
                run.questions.compactMap(\.grade).filter { $0.graderModel != run.quizGenerationModel }
            }
            let gradingErrorQuestionCount = questions.filter { $0.gradingError != nil }.count
            let sameModelGradedQuestionCount = combinationRuns.flatMap { run in
                run.questions.compactMap(\.grade).filter { $0.graderModel == run.quizGenerationModel }
            }.count
            let formProblemQuestionCount = combinationRuns.map { run in
                run.questions.filter {
                    qualityCheckQuestionFormProblem(
                        questionKind: $0.kind, questionText: $0.text, choices: $0.choices, modelAnswer: $0.modelAnswer, readingText: run.capturedPages.map(\.text).joined()
                    ) != nil
                }.count
            }
            .reduce(0, +)
            return QualityCheckCriteriaResult(
                quizGenerationInput: combinationRuns[0].quizGenerationInput,
                quizGenerationModel: combinationRuns[0].quizGenerationModel,
                questionPromptCandidate: combinationRuns[0].questionPromptCandidate,
                recordingCount: combinationRuns.count,
                recordingWithoutQuestionCount: recordingWithoutQuestionCount,
                questionCount: questions.count,
                nonBodyQuestionCount: nonBodyQuestionCount,
                evidenceQuoteInCorrectTextCount: questions.filter(\.evidenceQuoteIsInCorrectText).count,
                gradedQuestionCount: grades.count,
                gradedProblemQuestionCount: grades.filter(\.verdict.hasProblem).count,
                gradingErrorQuestionCount: gradingErrorQuestionCount,
                sameModelGradedQuestionCount: sameModelGradedQuestionCount,
                formProblemQuestionCount: formProblemQuestionCount,
                verboseQuestionCount: combinationRuns.flatMap(\.rejectedQuestions).filter {
                    $0.question.kind != QuestionKind.fillInTheBlank.rawValue && isVerboseQuestionText(text: $0.question.text)
                }
                .count,
                failedCriteria: (recordingWithoutQuestionCount > 0 ? ["問いが 0 問の録画が \(recordingWithoutQuestionCount) 本ある"] : [])
                    + (nonBodyQuestionCount > 0 ? ["本文でない画面から作られた問いが \(nonBodyQuestionCount) 問ある"] : [])
                    + (formProblemQuestionCount > 0 ? ["問いの文が答えの形と合わない問いが \(formProblemQuestionCount) 問ある"] : [])
                    + (gradingErrorQuestionCount > 0 ? ["採点に失敗した問いが \(gradingErrorQuestionCount) 問ある"] : [])
                    + (sameModelGradedQuestionCount > 0
                        ? ["問いを作ったモデルと同じモデルでしか採点していない問いが \(sameModelGradedQuestionCount) 問ある (別のモデルを --grader-model で選ぶ)"] : [])
                    + (!grades.isEmpty && Double(grades.filter(\.verdict.hasProblem).count) / Double(grades.count) > qualityCheckMaximumGradedProblemRate
                        ? ["別のモデルの採点で合っていない項目のある問いが \(grades.filter(\.verdict.hasProblem).count) / \(grades.count) 問で、上限の \(qualityCheckMaximumGradedProblemRate) を上回る"]
                        : [])
            )
        }
    }
#endif
