#if DEBUG
    import CoreGraphics
    import Foundation
    import SwiftData

    /// 見本の録画から問いまでを通しで動かした結果 (`runSampleReadingPipeline`)。
    struct SampleReadingPipelineResult {
        /// 録画から足したページと、そのページに最も近い正解の本文のページの位置 (`sampleReadingCorrectBodyPageTexts` の中の位置) と一致の度合い (`sampleReadingMatchRate`)、
        /// そのページが本文でない画面 (表紙・目次・索引・奥付のページか、本文の上の表示) から作られたか。取り込んだ順。
        ///
        /// 本文でない画面から作られたかは、本文でない画面の正解の文 (`sampleReadingNonBodyTexts`) のどれかとの一致の度合いが、
        /// 本文のページとの一致の度合いより高いかで決める。本文のページの上に表示が出た画面は、本文の方が長いため本文のページになる。
        /// めくる動きの途中の画面から抽出した本文も、直前のページと違えば 1 ページになる (アプリの取り込みと同じ見分け方のため)。
        /// そのため、ページの数は正解のページの数より多いことがある。
        let capturedPageMatches: [(capturedPage: CapturedPage, closestCorrectPageIndex: Int, matchRate: Double, isNonBodyScreen: Bool)]
        /// 正解のページごとの、最も近い録画から足したページとの一致の度合い。正解の順。録画から足したページが無い時は、どのページも 0。
        let correctPageMatchRates: [Double]
        /// 録画の画面のうち、ページにせずに除いた画面と理由 (`saveCapturedPages` の `recordExcludedScreen`)。除いた順。
        let excludedScreens: [ExcludedCapturedScreen]
        /// 作った問いと、その根拠の引用が正解の本文のどこかに、検査と同じ比べ方 (`isEvidenceQuoteInReadingText`) で含まれるか、
        /// 正解の本文には無く、本文でない画面の正解の文 (`sampleReadingNonBodyTexts`) か本文でない画面から取り込んだページの文にあるか (本文でない画面から作った問いか)。問いを作った順。問いを作れなかった時は空。
        let questionEvidenceChecks: [(question: Question, evidenceQuoteIsInCorrectText: Bool, evidenceQuoteIsOnlyInNonBodyText: Bool)]
        /// モデルが返したが検査で捨てた問いと、捨てた理由と、その根拠の引用が正解の本文のどこかに、検査と同じ比べ方 (`isEvidenceQuoteInReadingText`) で含まれるか。
        /// 生成器が `recordQuestionAttempt` に渡した順。生成器が結果を渡さない時 (偽の生成器) と、問いの段まで進まなかった時は空。
        let rejectedQuestionChecks: [(question: Question, rejectionReason: QuestionRejectionReason, evidenceQuoteIsInCorrectText: Bool, evidenceQuoteIsOnlyInNonBodyText: Bool)]
        /// モデルが問い 1 問を返せなかった時の error。生成器が `recordQuestionAttempt` に渡した順。
        /// 1 問でも作れた時は `questionMakingError` が nil でも、ここには失敗した問いの error が残る。
        let questionAttemptErrors: [any Error]
        /// モデルが返した問いの数 (検査を通った問いと捨てた問いの合計)。生成器が `recordQuestionAttempt` に渡した結果から数え、
        /// 問いの段が後から失敗して `questionEvidenceChecks` が空になった時も、それまでに返した問いを数える。
        /// 生成器が結果を 1 つも渡さない時 (偽の生成器と、問いの段まで進まなかった時) は、作った問いの数 (`questionEvidenceChecks` の数)。
        let returnedQuestionCount: Int
        /// 録画から画面を取り出してページを足し終えるまでにかかった時間 (本文の抽出を含む)。
        let pageSavingDuration: Duration
        /// 問いを作り終えるまで (作れなかった時は失敗するまで) にかかった時間 (モデルを呼ぶ時間を含む)。
        let questionMakingDuration: Duration
        /// 問いを作れなかった時の error (`makeQuizQuestions` が投げたもの)。作れた時は nil。
        ///
        /// 投げずに結果に入れるのは、問いの段が失敗しても、抽出した本文と一致の度合いを比べる材料として残すため (品質チェックの macOS アプリ `DoquizQualityCheck`)。
        let questionMakingError: (any Error)?
    }

    /// 見本の本 `book` を読んだ見本の読書の画面の録画 `videoURL` を、アプリの取り込みの後の処理 (ページの見分け・本文の抽出・問いの作成) にそのまま通し、
    /// 段ごとの結果を `book` の正解の本文 (`sampleReadingCorrectBodyPageTexts`) と本文でない画面の正解の文 (`sampleReadingNonBodyTexts`) と比べて返す。
    ///
    /// 録画を通す処理は `runRecordedReadingPipeline` で、本・読書の記録・ページ・問いを `modelContext` に保存する。
    /// 冪等ではない: 呼ぶたびに本と読書の記録を 1 件ずつ作り、ページと問いを足す。
    /// - Parameters:
    ///   - book: 録画に映る見本の本
    ///   - pageTextExtractor: 本文の抽出 (アプリは `VisionPageTextExtractor`)
    ///   - makeQuizEngine: 問いの作成 (端末内のモデルか、偽の生成器) を返す。ページを足し終えた後に 1 回呼び、足したページの画像を取り込んだ順に渡す
    ///     (ページの本文と同じ数・同じ順)。問い 1 問ごとの結果を受け取る `recordQuestionAttempt` も渡し、生成器が渡した結果のうち、
    ///     捨てた問いを `rejectedQuestionChecks` に、失敗を `questionAttemptErrors` に入れる
    ///   - questionKinds: 本の出題の設定の、出題する問いの種類
    /// - Throws: 動画を読めない時と、本・読書の記録・ページの保存に失敗した時。`makeQuizEngine` が返した生成器が問いを作れなかった時と使えない時は投げずに、
    ///   `questionMakingError` に入れて返す
    func runSampleReadingPipeline(
        videoURL: URL,
        book sampleReadingBook: SampleReadingBook,
        pageTextExtractor: any PageTextExtractor,
        makeQuizEngine: (_ capturedPageImages: [CGImage], _ recordQuestionAttempt: @escaping (QuestionAttempt) -> Void) -> any QuizEngine,
        questionKinds: [QuestionKind],
        modelContext: ModelContext
    ) async throws -> SampleReadingPipelineResult {
        let recordedReading = try await runRecordedReadingPipeline(
            videoURL: videoURL,
            book: Book(id: UUID(), createdDateTime: .now, title: sampleReadingBook.title, questionKinds: questionKinds, questionGuidance: nil),
            pageTextExtractor: pageTextExtractor,
            makeQuizEngine: makeQuizEngine,
            modelContext: modelContext
        )
        let questions = recordedReading.questions
        let questionAttempts = recordedReading.questionAttempts
        let capturedPages = recordedReading.readingSession.capturedPages.sorted { $0.capturedDateTime < $1.capturedDateTime }
        // 根拠の引用が正解の本文に含まれるかは、検査 (`questionRejectionReason`) と同じ比べ方 (`isEvidenceQuoteInReadingText`) で決める
        let correctPageTexts = sampleReadingCorrectBodyPageTexts(book: sampleReadingBook)
        let nonBodyTexts = sampleReadingNonBodyTexts(book: sampleReadingBook)
        let correctText = correctPageTexts.joined()
        let capturedPageMatches = capturedPages.map { capturedPage in
            let matchRates = correctPageTexts.map { sampleReadingMatchRate(text: capturedPage.text, correctText: $0) }
            // 正解のページが無い本は無いが、無い時は最初のページの位置と一致の度合い 0 にする (どのページとも一致しないことを表すため)
            let closestCorrectPageIndex = matchRates.indices.max { matchRates[$0] < matchRates[$1] } ?? 0
            let matchRate = matchRates.isEmpty ? 0 : matchRates[closestCorrectPageIndex]
            return (
                capturedPage: capturedPage,
                closestCorrectPageIndex: closestCorrectPageIndex,
                matchRate: matchRate,
                isNonBodyScreen: sampleReadingIsNonBodyScreen(capturedText: capturedPage.text, bodyMatchRate: matchRate, nonBodyTexts: nonBodyTexts)
            )
        }
        /// `evidenceQuote` が、この録画の本文でない画面から作った問いの引用か (`sampleReadingIsEvidenceQuoteOnlyInNonBodyText`)。
        func isEvidenceQuoteOnlyInNonBodyText(evidenceQuote: String) -> Bool {
            sampleReadingIsEvidenceQuoteOnlyInNonBodyText(
                evidenceQuote: evidenceQuote,
                correctText: correctText,
                nonBodyTexts: nonBodyTexts,
                nonBodyCapturedTexts: capturedPageMatches.filter(\.isNonBodyScreen).map(\.capturedPage.text)
            )
        }
        return SampleReadingPipelineResult(
            capturedPageMatches: capturedPageMatches,
            correctPageMatchRates: correctPageTexts.map { correctPageText in
                capturedPages.map { sampleReadingMatchRate(text: $0.text, correctText: correctPageText) }.max() ?? 0
            },
            excludedScreens: recordedReading.excludedScreens,
            questionEvidenceChecks: questions.map { question in
                (
                    question,
                    isEvidenceQuoteInReadingText(evidenceQuote: question.evidenceQuote, readingText: correctText),
                    isEvidenceQuoteOnlyInNonBodyText(evidenceQuote: question.evidenceQuote)
                )
            },
            rejectedQuestionChecks: questionAttempts.compactMap { questionAttempt in
                guard case .rejected(let question, let rejectionReason) = questionAttempt else {
                    return nil
                }
                return (
                    question,
                    rejectionReason,
                    isEvidenceQuoteInReadingText(evidenceQuote: question.evidenceQuote, readingText: correctText),
                    isEvidenceQuoteOnlyInNonBodyText(evidenceQuote: question.evidenceQuote)
                )
            },
            questionAttemptErrors: questionAttempts.compactMap { questionAttempt in
                guard case .failed(let error) = questionAttempt else {
                    return nil
                }
                return error
            },
            returnedQuestionCount: questionAttempts.isEmpty
                ? questions.count
                : questionAttempts.filter { questionAttempt in
                    if case .failed = questionAttempt {
                        return false
                    }
                    return true
                }
                .count,
            pageSavingDuration: recordedReading.pageSavingDuration,
            questionMakingDuration: recordedReading.questionMakingDuration,
            questionMakingError: recordedReading.questionMakingError
        )
    }

    /// 読書の画面の録画を、アプリの取り込みの後の処理に通した結果 (`runRecordedReadingPipeline`)。
    struct RecordedReadingPipelineResult {
        /// 録画から足したページと作った問いを持つ、読書の記録。
        let readingSession: ReadingSession
        /// 作った問い。作った順。問いを作れなかった時は空。
        let questions: [Question]
        /// 生成器が `recordQuestionAttempt` に渡した、問い 1 問ごとの結果。渡した順。生成器が結果を渡さない時 (偽の生成器) と、問いの段まで進まなかった時は空。
        let questionAttempts: [QuestionAttempt]
        /// 録画の画面のうち、ページにせずに除いた画面と理由 (`saveCapturedPages` の `recordExcludedScreen`)。除いた順。
        let excludedScreens: [ExcludedCapturedScreen]
        /// 録画から画面を取り出してページを足し終えるまでにかかった時間 (本文の抽出を含む)。
        let pageSavingDuration: Duration
        /// 問いを作り終えるまで (作れなかった時は失敗するまで) にかかった時間 (モデルを呼ぶ時間を含む)。
        let questionMakingDuration: Duration
        /// 問いを作れなかった時の error (`makeQuizQuestions` が投げたもの)。作れた時は nil。
        let questionMakingError: (any Error)?
    }

    /// 本 `book` を読んだ読書の画面の録画 `videoURL` を、アプリの取り込みの後の処理 (ページの見分け・本文の抽出・問いの作成) にそのまま通して返す。
    ///
    /// 見本の録画の品質チェック (`runSampleReadingPipeline`) と、実機から送られたフィードバックの動画から問いを作り直す処理 (`replayFeedback`) の両方が使う。
    /// 取り込みの部品だけを動画の読み出し (`VideoScreenCapture`) に差し替え、ページを足す処理は `saveCapturedPages`、問いを作る処理は `makeQuizQuestions` を使う。
    /// 足したページの画像はメモリの中にだけ持ち、問いを作る前に `makeQuizEngine` へ渡す (画像の入力で問いを作るため。保存データには書かない)。
    /// 動画からは `readingPauseAfterEachImage` ごとの画面を取り出す。ページを足す処理は、待たずに次の画面へ進む (動画の時間の上で間隔を空けているため)。
    /// `book`・読書の記録・ページ・問いを `modelContext` に保存する (呼び出し側は、端末に書き込まないメモリ内の保存先を渡す。`.claude/rules/swiftdata.md`)。
    /// 冪等ではない: 呼ぶたびに読書の記録を 1 件作り、ページと問いを足す。
    /// - Parameters:
    ///   - book: 録画に映る本。出題の設定 (問いの種類・問いの作り方の指示) で問いを作る。保存先にまだ入れていない本か、`modelContext` に入れた本 (前の読書の記録を付ける時) を渡す
    ///   - pageTextExtractor: 本文の抽出 (アプリは `VisionPageTextExtractor`)
    ///   - makeQuizEngine: 問いの作成を返す。ページを足し終えた後に 1 回呼び、足したページの画像を取り込んだ順に渡す (ページの本文と同じ数・同じ順)。
    ///     問い 1 問ごとの結果を受け取る `recordQuestionAttempt` も渡す
    /// - Throws: 動画を読めない時と、本・読書の記録・ページの保存に失敗した時。問いを作れなかった時は投げずに `questionMakingError` に入れて返す
    func runRecordedReadingPipeline(
        videoURL: URL,
        book: Book,
        pageTextExtractor: any PageTextExtractor,
        makeQuizEngine: (_ capturedPageImages: [CGImage], _ recordQuestionAttempt: @escaping (QuestionAttempt) -> Void) -> any QuizEngine,
        modelContext: ModelContext
    ) async throws -> RecordedReadingPipelineResult {
        modelContext.insert(book)
        let readingSession = ReadingSession(id: UUID(), startedDateTime: .now, endedDateTime: nil, book: book)
        modelContext.insert(readingSession)
        try modelContext.save()

        // ページの取り込んだ日時は、取り込んだ順に並ぶよう、読書を始めた日時から 1 秒ずつ進める (並べる処理が日時の順で並べるため)。
        var capturedPageCount = 0
        var capturedPageImages: [CGImage] = []
        var excludedScreens: [ExcludedCapturedScreen] = []
        let clock = ContinuousClock()
        let pageSavingStart = clock.now
        try await saveCapturedPages(
            capturedImages: try await VideoScreenCapture(videoURL: videoURL, frameInterval: readingPauseAfterEachImage).start(),
            readingSession: readingSession,
            pageTextExtractor: pageTextExtractor,
            modelContext: modelContext,
            currentDateTime: {
                capturedPageCount += 1
                return readingSession.startedDateTime.addingTimeInterval(TimeInterval(capturedPageCount))
            },
            recordExcludedScreen: { excludedScreens.append($0) },
            pauseAfterEachImage: .zero,
            // 録画から読んだ画面は、動画に残し直さない (元の録画がある)。
            recordCapturedImage: { _ in },
            keepPageImage: { capturedPageImages.append($0) },
            save: { try modelContext.save() }
        )
        let pageSavingDuration = clock.now - pageSavingStart
        var questionAttempts: [QuestionAttempt] = []
        let questionMakingStart = clock.now
        let questions: [Question]
        let questionMakingError: (any Error)?
        do {
            questions = try await makeQuizQuestions(
                book: book,
                readingSession: readingSession,
                quizEngine: makeQuizEngine(capturedPageImages, { questionAttempts.append($0) }),
                modelContext: modelContext,
                save: { try modelContext.save() }
            )
            questionMakingError = nil
        } catch {
            questions = []
            questionMakingError = error
        }
        return RecordedReadingPipelineResult(
            readingSession: readingSession,
            questions: questions,
            questionAttempts: questionAttempts,
            excludedScreens: excludedScreens,
            pageSavingDuration: pageSavingDuration,
            questionMakingDuration: clock.now - questionMakingStart,
            questionMakingError: questionMakingError
        )
    }

    /// 抽出した本文 `text` が、正解の本文 `correctText` とどれだけ一致するかを、0 (まったく違う) から 1 (同じ) の値で返す。
    ///
    /// 両方から空白と改行を除いた文字の並び (`sampleReadingComparedText`) の編集距離 (1 文字の挿入・削除・置き換えの回数) を、長い方の文字数で割って 1 から引く。
    /// 空白と改行を除くのは、文字認識が画面の行の折り返しごとに改行を入れ、正解の本文の改行の位置と合わないため。
    /// 両方とも空の時は 1 を返す。
    nonisolated func sampleReadingMatchRate(text: String, correctText: String) -> Double {
        let characters = Array(sampleReadingComparedText(text: text))
        let correctCharacters = Array(sampleReadingComparedText(text: correctText))
        guard let longerCount = [characters.count, correctCharacters.count].max(), longerCount > 0 else {
            return 1
        }
        // 編集距離を 1 行ずつ求める (前の行だけを持ち、表の全体を持たない)。
        var previousRow = Array(0...correctCharacters.count)
        for (characterIndex, character) in characters.enumerated() {
            var currentRow = [characterIndex + 1]
            for (correctCharacterIndex, correctCharacter) in correctCharacters.enumerated() {
                currentRow.append(
                    min(
                        previousRow[correctCharacterIndex + 1] + 1,
                        currentRow[correctCharacterIndex] + 1,
                        previousRow[correctCharacterIndex] + (character == correctCharacter ? 0 : 1)
                    )
                )
            }
            previousRow = currentRow
        }
        return 1 - Double(previousRow[correctCharacters.count]) / Double(longerCount)
    }

    /// 本文を比べるために、`text` から空白 (全角の空白を含む) と改行を除いて返す。
    nonisolated func sampleReadingComparedText(text: String) -> String {
        text.filter { !$0.isWhitespace }
    }

    /// 取り込んだ文 `capturedText` が、本文でない画面から作られたページかを返す。
    ///
    /// 本文でない画面の正解の文 `nonBodyTexts` のどれかとの一致の度合いが、最も近い本文のページとの一致の度合い `bodyMatchRate` より高い時に true。
    /// 本文のページの上に表示が出た画面は、本文の方が長いため本文のページになる。`nonBodyTexts` が空の本 (このアプリのために書いた本) は、どのページも false。
    func sampleReadingIsNonBodyScreen(capturedText: String, bodyMatchRate: Double, nonBodyTexts: [String]) -> Bool {
        // 本文でない画面の文が無い時は 0 にして、本文との一致の度合い (0 以上) を超えないようにする
        (nonBodyTexts.map { sampleReadingMatchRate(text: capturedText, correctText: $0) }.max() ?? 0) > bodyMatchRate
    }

    /// 問いの根拠の引用 `evidenceQuote` が、本文でない画面から作った問いの引用かを返す。
    ///
    /// 正解の本文 `correctText` に無く、本文でない画面の正解の文 `nonBodyTexts` か、本文でない画面から取り込んだページの文 `nonBodyCapturedTexts` のどれかにある時に true。
    /// 取り込んだページの文でも見るのは、文字認識が読み違えた奥付・目次の文を引用した問いも数えるため。比べ方は問いの検査と同じ (`isEvidenceQuoteInReadingText`)。
    func sampleReadingIsEvidenceQuoteOnlyInNonBodyText(
        evidenceQuote: String,
        correctText: String,
        nonBodyTexts: [String],
        nonBodyCapturedTexts: [String]
    ) -> Bool {
        !isEvidenceQuoteInReadingText(evidenceQuote: evidenceQuote, readingText: correctText)
            && (nonBodyTexts + nonBodyCapturedTexts).contains { isEvidenceQuoteInReadingText(evidenceQuote: evidenceQuote, readingText: $0) }
    }
#endif
