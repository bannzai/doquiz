#if DEBUG
    import Foundation

    /// 品質チェックの macOS アプリ (`DoquizQualityCheck`) が 1 回の実行で書き出す報告。JSON (`qualityCheckReportJSON`) とテキスト (`qualityCheckReportText`) に書き出す。
    ///
    /// 見本の録画ごと・問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) ごとに、録画から問いまでを通しで動かした結果 (`runSampleReadingPipeline`) と、
    /// 判定のモデル × 判定の指示の文の候補ごとに、答えの判定の見本を判定した結果 (`judgementRuns`) を並べる。
    /// JSON は前の回と値を比べるため、テキストは人が表で読むために書き出す。
    ///
    /// 報告の型 (`QualityCheckRun`・`QualityCheckCapturedPage`・`QualityCheckQuestion`) を通しの結果 (`SampleReadingPipelineResult`) と
    /// `Question`・`CapturedPage` から分けて置くのは、JSON に書き出すため。`Question` と `CapturedPage` は SwiftData の `@Model` で
    /// 読書の記録への参照を持ち、そのままでは JSON にできない。通しの結果も tuple と `Duration`・`any Error` を持つため Codable にできない。
    /// 報告は SwiftData を使わずに jq と人が読む形にする (CI の jq と前の回との比較)。
    nonisolated struct QualityCheckReport: Codable, Equatable {
        /// 実行を始めた日時。
        let startedDateTime: Date
        /// 実行したリポジトリの commit。渡されなかった時は nil。
        let commitHash: String?
        /// 録画と問いの作り方の組み合わせごとの結果。実行した順。
        let runs: [QualityCheckRun]
        /// `runs` の、問いの作り方ごとの合格の基準に対する結果 (`qualityCheckCriteriaResults`)。
        ///
        /// `runs` から求められる値を JSON に書き出すのは、前の回の JSON と基準の結果を jq で比べるため。値は `appending` が `runs` から求め直す。
        let criteriaResults: [QualityCheckCriteriaResult]
        /// 答えの判定の見本 (`judgementSamples`) を、モデルと判定の指示の文の候補の組み合わせごとに判定した結果。実行した順。
        /// 既定を空にしているのは、判定の見本を動かす前から報告を作っていた処理とテストが、判定を含まないため。
        var judgementRuns: [QualityCheckJudgementRun] = []
    }

    /// 品質チェックの、見本の録画 1 本と問いの作り方 1 つの組み合わせの結果。
    nonisolated struct QualityCheckRun: Codable, Equatable {
        /// 見本の録画の本 (`SampleReadingBook.id`)。
        let bookID: String
        /// 見本の録画の書き方の向き。
        let writingDirection: SampleReadingWritingDirection
        /// 問いを作る時の入力。
        let quizGenerationInput: QuizGenerationInput
        /// 問いを作るモデル (`QuizGenerationModel` の生の値か、偽のモデルの時は `qualityCheckFakeModelName`)。
        let quizGenerationModel: String
        /// 問いを作るモデルへの指示の文の候補。偽のモデルの時は使わない (偽のモデルは指示の文を見ないため)。
        /// 既定を配るビルドの候補にしているのは、候補を選べるようにする前の結果を作る処理とテストが、配るビルドの文で作っていたため。
        var questionPromptCandidate = releasedQuestionPromptCandidate
        /// 結果の種類。
        let status: QualityCheckRunStatus
        /// 飛ばした理由か、問いを作れなかった時の失敗の説明。問いを作れた時は nil。
        let reason: String?
        /// 録画から足したページ。取り込んだ順。飛ばした時は空。
        let capturedPages: [QualityCheckCapturedPage]
        /// 正解のページごとの、最も近い録画から足したページとの一致の度合い (`SampleReadingPipelineResult.correctPageMatchRates`)。正解の順。飛ばした時は空。
        let correctPageMatchRates: [Double]
        /// 録画の画面のうち、ページにせずに除いた画面と理由 (`SampleReadingPipelineResult.excludedScreens`)。除いた順。飛ばした時は空。
        let excludedScreens: [ExcludedCapturedScreen]
        /// 作った問い (検査を通った問い)。作った順。飛ばした時と作れなかった時は空。
        let questions: [QualityCheckQuestion]
        /// モデルが返したが、検査 (`questionRejectionReason`) で捨てた問い。作った順。飛ばした時と、生成器が問いごとの結果を渡さない時 (偽のモデル) は空。
        let rejectedQuestions: [QualityCheckRejectedQuestion]
        /// モデルが問い 1 問を返せなかった時の失敗の説明。作ろうとした順。飛ばした時と、生成器が問いごとの結果を渡さない時は空。
        let questionAttemptErrors: [String]
        /// モデルが返した問いの数 (`SampleReadingPipelineResult.returnedQuestionCount`)。飛ばした時は 0。
        let returnedQuestionCount: Int
        /// ページを足し終えるまでにかかった秒数 (本文の抽出を含む)。飛ばした時は nil。
        let pageSavingSeconds: Double?
        /// 問いを作り終えるまで (作れなかった時は失敗するまで) にかかった秒数。飛ばした時は nil。
        let questionMakingSeconds: Double?
    }

    /// 品質チェックの組み合わせ 1 つの結果の種類。
    nonisolated enum QualityCheckRunStatus: String, Codable {
        /// 問いを作れた (問いが 0 問だった時を含む)。
        case ok
        /// 組み合わせを使えないため、動かさなかった (API キーが無い・PCC が使えない・画像を受け付けない等)。
        case skipped
        /// 動かしたが、問いを作れなかった。
        case failed
    }

    /// 品質チェックの報告の、録画から足したページ 1 つ。
    nonisolated struct QualityCheckCapturedPage: Codable, Equatable {
        /// 抽出した本文。
        let text: String
        /// 最も近い正解のページの番号 (1 から数える)。
        let closestCorrectPageNumber: Int
        /// 最も近い正解のページとの一致の度合い (`sampleReadingMatchRate`)。
        let matchRate: Double
        /// 本文でない画面 (表紙・目次・索引・奥付のページか、本文の上の表示) から作られたページか (`SampleReadingPipelineResult.capturedPageMatches`)。
        let isNonBodyScreen: Bool
    }

    /// 品質チェックの報告の、作った問い 1 つ。値は `Question` の同じ名前の値。
    nonisolated struct QualityCheckQuestion: Codable, Equatable {
        /// 問いの種類 (`QuestionKind` の生の値)。
        let kind: String
        /// 問いの文。
        let text: String
        /// 選択肢。
        let choices: [String]
        /// 模範の答え。
        let modelAnswer: String
        /// 根拠の引用。
        let evidenceQuote: String
        /// 根拠の引用が正解の本文に、検査と同じ比べ方 (`isEvidenceQuoteInReadingText`) で含まれるか。
        let evidenceQuoteIsInCorrectText: Bool
        /// 根拠の引用が正解の本文に無く、本文でない画面の正解の文か本文でない画面から取り込んだページの文にあるか (本文でない画面から作った問いか)。
        let evidenceQuoteIsOnlyInNonBodyText: Bool
        /// 採点役のモデルの採点。採点しなかった時 (偽のモデル・検査で捨てた問い) と採点に失敗した時は nil。
        let grade: QualityCheckQuestionGrade?
        /// 採点に失敗した時の説明。失敗しなかった時は nil。
        let gradingError: String?
    }

    /// 品質チェックの報告の、モデルが返したが検査で捨てた問い 1 つ。
    nonisolated struct QualityCheckRejectedQuestion: Codable, Equatable {
        /// 捨てた問い。
        let question: QualityCheckQuestion
        /// 捨てた理由。
        let rejectionReason: QuestionRejectionReason
    }

    /// 品質チェックの報告で、偽のモデル (`PageQuotingQuizEngine`) で問いを作った時のモデルの名前。
    let qualityCheckFakeModelName = "fake"

    /// 見本の本 `bookID` の録画から問いまでを通しで動かした結果 `result` を、報告の組み合わせ 1 つの結果にして返す。
    ///
    /// 問いを作れなかった時 (`result.questionMakingError` がある時) は `failed` にし、失敗の説明を `reason` に入れる。
    /// 作った問いの採点は `gradeQuestion` で付ける (`result.questionEvidenceChecks` の問いを 1 問ずつ渡し、採点か失敗の説明を返す)。
    /// 採点しない時 (偽のモデル) は、nil を返す処理を渡す。
    func qualityCheckRun(
        bookID: String,
        writingDirection: SampleReadingWritingDirection,
        quizGenerationInput: QuizGenerationInput,
        quizGenerationModelName: String,
        // 既定を配るビルドの候補にしているのは、候補を選べるようにする前の呼び出し (偽のモデルとテスト) が、配るビルドの文で作っていたため
        questionPromptCandidate: QuestionPromptCandidate = releasedQuestionPromptCandidate,
        result: SampleReadingPipelineResult,
        gradeQuestion: (Question) async -> Result<QualityCheckQuestionGrade, QualityCheckGradingError>?
    ) async -> QualityCheckRun {
        var questions: [QualityCheckQuestion] = []
        for questionEvidenceCheck in result.questionEvidenceChecks {
            questions.append(
                qualityCheckQuestion(
                    question: questionEvidenceCheck.question,
                    evidenceQuoteIsInCorrectText: questionEvidenceCheck.evidenceQuoteIsInCorrectText,
                    evidenceQuoteIsOnlyInNonBodyText: questionEvidenceCheck.evidenceQuoteIsOnlyInNonBodyText,
                    gradeResult: await gradeQuestion(questionEvidenceCheck.question)
                )
            )
        }
        return QualityCheckRun(
            bookID: bookID,
            writingDirection: writingDirection,
            quizGenerationInput: quizGenerationInput,
            quizGenerationModel: quizGenerationModelName,
            questionPromptCandidate: questionPromptCandidate,
            status: result.questionMakingError == nil ? .ok : .failed,
            reason: result.questionMakingError.map { String(describing: $0) },
            capturedPages: result.capturedPageMatches.map {
                QualityCheckCapturedPage(
                    text: $0.capturedPage.text,
                    closestCorrectPageNumber: $0.closestCorrectPageIndex + 1,
                    matchRate: $0.matchRate,
                    isNonBodyScreen: $0.isNonBodyScreen
                )
            },
            correctPageMatchRates: result.correctPageMatchRates,
            excludedScreens: result.excludedScreens,
            questions: questions,
            rejectedQuestions: result.rejectedQuestionChecks.map {
                QualityCheckRejectedQuestion(
                    question: qualityCheckQuestion(
                        question: $0.question,
                        evidenceQuoteIsInCorrectText: $0.evidenceQuoteIsInCorrectText,
                        evidenceQuoteIsOnlyInNonBodyText: $0.evidenceQuoteIsOnlyInNonBodyText,
                        gradeResult: nil
                    ),
                    rejectionReason: $0.rejectionReason
                )
            },
            questionAttemptErrors: result.questionAttemptErrors.map { String(describing: $0) },
            returnedQuestionCount: result.returnedQuestionCount,
            pageSavingSeconds: result.pageSavingDuration / .seconds(1),
            questionMakingSeconds: result.questionMakingDuration / .seconds(1)
        )
    }

    /// `question` と、その根拠の引用が正解の本文に含まれるか `evidenceQuoteIsInCorrectText`、本文でない画面の文にだけ含まれるか
    /// `evidenceQuoteIsOnlyInNonBodyText`、採点の結果 `gradeResult` (採点しなかった時は nil) を、報告の問い 1 つにして返す。
    private func qualityCheckQuestion(
        question: Question,
        evidenceQuoteIsInCorrectText: Bool,
        evidenceQuoteIsOnlyInNonBodyText: Bool,
        gradeResult: Result<QualityCheckQuestionGrade, QualityCheckGradingError>?
    ) -> QualityCheckQuestion {
        QualityCheckQuestion(
            kind: question.kind.rawValue,
            text: question.text,
            choices: question.choices,
            modelAnswer: question.modelAnswer,
            evidenceQuote: question.evidenceQuote,
            evidenceQuoteIsInCorrectText: evidenceQuoteIsInCorrectText,
            evidenceQuoteIsOnlyInNonBodyText: evidenceQuoteIsOnlyInNonBodyText,
            grade: try? gradeResult?.get(),
            gradingError: {
                guard case .failure(let gradingError) = gradeResult else {
                    return nil
                }
                return gradingError.description
            }()
        )
    }

    /// 採点役のモデルが問い 1 問を採点できなかったことを表す error。
    nonisolated struct QualityCheckGradingError: Error, CustomStringConvertible {
        /// 採点できなかった理由。
        let description: String
    }

    /// 使えないため動かさなかった組み合わせの結果を返す。`reason` は使えない理由 (`quizGenerationUnavailableReason` が返した文)。
    func skippedQualityCheckRun(
        bookID: String,
        writingDirection: SampleReadingWritingDirection,
        quizGenerationInput: QuizGenerationInput,
        quizGenerationModelName: String,
        // 既定を配るビルドの候補にしているのは、候補を選べるようにする前の呼び出し (偽のモデルとテスト) が、配るビルドの文で作っていたため
        questionPromptCandidate: QuestionPromptCandidate = releasedQuestionPromptCandidate,
        reason: String
    ) -> QualityCheckRun {
        QualityCheckRun(
            bookID: bookID,
            writingDirection: writingDirection,
            quizGenerationInput: quizGenerationInput,
            quizGenerationModel: quizGenerationModelName,
            questionPromptCandidate: questionPromptCandidate,
            status: .skipped,
            reason: reason,
            capturedPages: [],
            correctPageMatchRates: [],
            excludedScreens: [],
            questions: [],
            rejectedQuestions: [],
            questionAttemptErrors: [],
            returnedQuestionCount: 0,
            pageSavingSeconds: nil,
            questionMakingSeconds: nil
        )
    }

    /// `report` を JSON にして返す。キーは名前の順に並べ、日時は ISO 8601 にする (前の回の JSON と差分で比べやすくするため)。
    func qualityCheckReportJSON(report: QualityCheckReport) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(report)
    }

    /// `report` を人が読むテキストにして返す。
    ///
    /// 先頭に組み合わせごとの要約の表 (Markdown の表。PR の本文にそのまま貼れるため) を置き、その後に組み合わせごとの抽出した本文と作った問いを並べる。
    func qualityCheckReportText(report: QualityCheckReport) -> String {
        return
            ([
                "# 品質チェックの報告",
                "",
                "- 始めた日時: \(report.startedDateTime.formatted(.iso8601))",
                "- commit: \(report.commitHash ?? "不明")",
                "",
                "## 合格の基準に対する結果",
                "",
                "基準と根拠は documents/quality-check-macos.md の「合格の基準」。録画をまたいで問いの作り方ごとに合算する。引用が本文にある問いの欄は、合否に使わない参考の値。採点の欄は、問いを作ったモデルと別のモデルの採点だけを数える。",
                "",
                "| 入力 | モデル | 問いの指示の文 | 判定 | 録画の数 | 問いが 0 問の録画 | 問いの数 | 回りくどいとして捨てた問い | 本文でない画面から作られた問い | 問いの文が答えの形と合わない問い | 引用が本文にある問い | 採点できた問い | 採点で合っていない項目のある問い | 採点に失敗した問い | 満たさなかった基準 |",
                "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
            ] as [String]
            + report.criteriaResults.map { criteriaResult in
                "| "
                    + [
                        criteriaResult.quizGenerationInput.rawValue,
                        criteriaResult.quizGenerationModel,
                        criteriaResult.questionPromptCandidate.rawValue,
                        criteriaResult.failedCriteria.isEmpty ? "合格" : "不合格",
                        "\(criteriaResult.recordingCount)",
                        "\(criteriaResult.recordingWithoutQuestionCount)",
                        "\(criteriaResult.questionCount)",
                        "\(criteriaResult.verboseQuestionCount)",
                        "\(criteriaResult.nonBodyQuestionCount)",
                        "\(criteriaResult.formProblemQuestionCount)",
                        "\(criteriaResult.evidenceQuoteInCorrectTextCount)",
                        "\(criteriaResult.gradedQuestionCount)",
                        "\(criteriaResult.gradedProblemQuestionCount)",
                        "\(criteriaResult.gradingErrorQuestionCount)",
                        criteriaResult.failedCriteria.joined(separator: "。"),
                    ]
                    .joined(separator: " | ") + " |"
            }
            + [
                "",
                "## 録画と問いの作り方ごとの結果",
                "",
                "| 本 | 録画 | 入力 | モデル | 問いの指示の文 | 状態 | ページ数 | 除いた画面の理由 | 正解の一致の最低 | モデルが返した問いの数 | 問いの数 | 検査で捨てた問いの理由 | 問いの失敗の数 | 引用が正解に含まれる問い | 本文でない画面から作られたページ | 抽出の秒数 | 問いの秒数 | 理由 |",
                "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |",
            ]
            + report.runs.map { (run: QualityCheckRun) -> String in
                // 値が無い欄 (飛ばした組み合わせ・正解のページが無い時) は、表の欄を空にせず「-」と書く (0 と読み違えないため)
                [
                    run.bookID,
                    run.writingDirection.rawValue,
                    run.quizGenerationInput.rawValue,
                    run.quizGenerationModel,
                    run.questionPromptCandidate.rawValue,
                    run.status.rawValue,
                    run.status == .skipped ? "-" : "\(run.capturedPages.count)",
                    run.status == .skipped ? "-" : qualityCheckExclusionReasonsText(excludedScreens: run.excludedScreens),
                    run.correctPageMatchRates.min().map { qualityCheckNumberText(number: $0) } ?? "-",  // 値が無い欄の印 (上のコメント)
                    run.status == .skipped ? "-" : "\(run.returnedQuestionCount)",
                    run.status == .skipped ? "-" : "\(run.questions.count)",
                    run.status == .skipped ? "-" : qualityCheckRejectionReasonsText(rejectedQuestions: run.rejectedQuestions),
                    run.status == .skipped ? "-" : "\(run.questionAttemptErrors.count)",
                    run.status == .skipped ? "-" : "\(run.questions.filter(\.evidenceQuoteIsInCorrectText).count)",
                    run.status == .skipped ? "-" : "\(run.capturedPages.filter(\.isNonBodyScreen).count)",
                    run.pageSavingSeconds.map { qualityCheckNumberText(number: $0) } ?? "-",  // 値が無い欄の印 (上のコメント)
                    run.questionMakingSeconds.map { qualityCheckNumberText(number: $0) } ?? "-",  // 値が無い欄の印 (上のコメント)
                    // 表の区切りの縦棒と改行を、理由の文の中で表を壊さない文字に置き換える
                    (run.reason ?? "").replacing("|", with: "/").replacing("\n", with: " "),
                ]
                .joined(separator: " | ")
            }
            .map { "| \($0) |" }
            + qualityCheckJudgementReportLines(judgementRuns: report.judgementRuns)
            + report.runs.filter { $0.status != .skipped }.flatMap { (run: QualityCheckRun) -> [String] in
                ["", "## \(run.bookID) × \(run.writingDirection.rawValue) × \(run.quizGenerationInput.rawValue) × \(run.quizGenerationModel) × \(run.questionPromptCandidate.rawValue)", "", "### 抽出した本文", ""]
                    + run.capturedPages.enumerated().map { index, capturedPage in
                        "- ページ \(index + 1) ("
                            + (capturedPage.isNonBodyScreen
                                ? "本文でない画面"
                                : "最も近い正解は本文の \(capturedPage.closestCorrectPageNumber) ページ目、一致の度合い \(qualityCheckNumberText(number: capturedPage.matchRate))")
                            + "): "
                            + capturedPage.text.replacing("\n", with: " ")
                    }
                    + ["", "### 除いた画面", ""]
                    + run.excludedScreens.enumerated().map { index, excludedScreen in
                        "- 除いた画面 \(index + 1) (理由: \(excludedScreen.reason.rawValue)): " + excludedScreen.text.replacing("\n", with: " ")
                    }
                    + ["", "### 作った問い", ""]
                    + run.questions.enumerated().map { index, question in
                        "- 問い \(index + 1) " + qualityCheckQuestionText(question: question, readingText: run.capturedPages.map(\.text).joined())
                    }
                    + ["", "### 検査で捨てた問い", ""]
                    + run.rejectedQuestions.enumerated().map { index, rejectedQuestion in
                        "- 捨てた問い \(index + 1) (理由: \(rejectedQuestion.rejectionReason.rawValue)) " + qualityCheckQuestionText(question: rejectedQuestion.question, readingText: run.capturedPages.map(\.text).joined())
                    }
                    + ["", "### 問いの失敗", ""]
                    + run.questionAttemptErrors.enumerated().map { index, questionAttemptError in
                        "- 失敗 \(index + 1): " + questionAttemptError.replacing("\n", with: " ")
                    }
            }).joined(separator: "\n") + "\n"
    }

    /// 報告の問い `question` を、本文の節の 1 行 (改行を空白に置き換えたもの) にして返す。採点があれば、項目ごとの採点と理由を後ろに足す。
    /// `readingText` は問いを作った本文 (`qualityCheckQuestionFormProblem` に渡す)。
    private func qualityCheckQuestionText(question: QualityCheckQuestion, readingText: String) -> String {
        ("[\(question.kind)] \(question.text) / 選択肢: \(question.choices.joined(separator: "・")) / 模範の答え: \(question.modelAnswer)"
            + " / 根拠の引用 (正解に含まれる: \(question.evidenceQuoteIsInCorrectText)、本文でない画面にだけある: \(question.evidenceQuoteIsOnlyInNonBodyText)): \(question.evidenceQuote)"
            + (question.grade.map { grade in
                " / 採点 (\(grade.graderModel)): 本文から答えられる \(grade.verdict.answerableFromText)、問いと答えの形が合う \(grade.verdict.questionMatchesAnswerForm)、"
                    + "模範の答えが正しい \(grade.verdict.modelAnswerIsCorrect)、本文と関係がある \(grade.verdict.relatedToText)。\(grade.verdict.comment)"
            } ?? "")  // 採点しなかった問い (偽のモデル・捨てた問い) は、採点の欄を書かない
            + (question.gradingError.map { " / 採点の失敗: \($0)" } ?? "")  // 採点に失敗していない問いは、失敗の欄を書かない
            // 形が合っている問いは、形の欄を書かない
            + (qualityCheckQuestionFormProblem(
                questionKind: question.kind, questionText: question.text, choices: question.choices, modelAnswer: question.modelAnswer, readingText: readingText
            ).map { " / 形が合わない: \($0)" } ?? ""))
            .replacing("\n", with: " ")
    }

    /// 検査で捨てた問い `rejectedQuestions` の理由ごとの数を、表の 1 欄の文 (例: `evidenceQuoteNotInReadingText 3, choicesNotDistinct 1`) にして返す。
    /// 理由は多い順、同じ数なら名前の順。捨てた問いが無い時は「0」を返す。
    func qualityCheckRejectionReasonsText(rejectedQuestions: [QualityCheckRejectedQuestion]) -> String {
        qualityCheckReasonCountsText(reasonNames: rejectedQuestions.map(\.rejectionReason.rawValue))
    }

    /// 理由の名前の並び `reasonNames` を、理由ごとの数の表の 1 欄の文 (例: `a 3, b 1`) にして返す。
    /// 理由は多い順、同じ数なら名前の順。空の時は「0」を返す。
    func qualityCheckReasonCountsText(reasonNames: [String]) -> String {
        guard !reasonNames.isEmpty else {
            return "0"
        }
        return Dictionary(grouping: reasonNames, by: { $0 })
            .map { (reasonName: $0.key, count: $0.value.count) }
            .sorted { ($1.count, $0.reasonName) < ($0.count, $1.reasonName) }
            .map { "\($0.reasonName) \($0.count)" }
            .joined(separator: ", ")
    }

    /// ページにせずに除いた画面 `excludedScreens` の理由ごとの数を、表の 1 欄の文 (例: `doquizShown 4, notBodyText 1`) にして返す。
    /// 理由は多い順、同じ数なら名前の順。除いた画面が無い時は「0」を返す。
    func qualityCheckExclusionReasonsText(excludedScreens: [ExcludedCapturedScreen]) -> String {
        qualityCheckReasonCountsText(reasonNames: excludedScreens.map(\.reason.rawValue))
    }

    /// 報告の数を、小数点以下 3 桁までの文にして返す (一致の度合いと秒数の違いを読むのに 3 桁で足り、表の幅を抑えるため)。
    func qualityCheckNumberText(number: Double) -> String {
        number.formatted(.number.precision(.fractionLength(0...3)))
    }
#endif
