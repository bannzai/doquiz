#if DEBUG
    import CoreGraphics
    import Foundation
    import FoundationModels
    import SwiftData

    /// 品質チェックのコマンドを動かし、プロセスの終了コードを返す。
    ///
    /// 問いの作り方 (入力 × モデル × 問いを作る指示の文の候補) ごとに、その中で見本の録画 (`sampleReadingRecordings`) ごとに `runSampleReadingPipeline` を動かし (PCC を全部の録画の最後にするため)、
    /// 作った問いを採点役のモデル (`options.graderModel`。偽のモデルの時は採点しない) で採点して、組み合わせが 1 つ終わるたびに
    /// `report.json` と `report.txt` を書き直す (途中でプロセスが落ちても、それまでの結果を残すため)。
    /// 録画を動かすのは `options.runsRecordings` の時だけで、`options.runsJudgementSamples` の時は録画の後に、判定の組み合わせごとに答えの判定の見本を判定して同じく書き直す。
    /// `options.feedbackURL` がある時 (`--feedback`) は、見本の録画も判定の見本も動かさず、フィードバックから問いを作り直して `feedback-report.json` と `feedback-report.txt` を書く (`runFeedbackReplayCommand`)。
    /// 使えない組み合わせは動かさずに理由を書く。OpenAI と Gemini の API キーは環境変数 `OPENAI_API_KEY`・`GEMINI_API_KEY` から読み
    /// (無い時は「API キーが保存されていない」で飛ばす)、値を報告にも出力にも書かない。
    /// 冪等ではない: モデルの出力と所要時間は呼ぶたびに変わり、報告を上書きする。
    /// - Returns: 0 は報告を書き出せた時 (組み合わせが失敗していても 0)、1 は録画かフィードバックを読めない・報告を書き出せない時、2 は引数を読めない時
    func runQualityCheckCommand(arguments: [String]) async -> Int32 {
        let options: QualityCheckOptions
        do {
            options = try qualityCheckOptions(arguments: arguments)
        } catch {
            writeStandardError(text: "\(error)")
            return 2
        }
        if let corpusDirectoryURL = options.corpusDirectoryURL {
            return await runQualityCheckCorpusCommand(options: options, corpusDirectoryURL: corpusDirectoryURL)
        }
        // 環境変数から読むのは、キーの値をリポジトリにも引数にも書かずに渡すため (issue #114 の「やること」)
        let apiKeys = qualityCheckAPIKeys(environment: ProcessInfo.processInfo.environment)
        if let feedbackURL = options.feedbackURL {
            return await runFeedbackReplayCommand(feedbackURL: feedbackURL, options: options, apiKeys: apiKeys)
        }
        var report = QualityCheckReport(startedDateTime: .now, commitHash: options.commitHash, runs: [], criteriaResults: [])
        let isGraderModelAvailable = quizGenerationModelState(
            quizGenerationModel: options.graderModel,
            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
            apiKey: apiKeys[options.graderModel]
        )
        .isModelAvailable
        do {
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            for recording in options.runsRecordings ? sampleReadingRecordings : [] {
                let videoURL = qualityCheckRecordingURL(options: options, bookID: recording.book.id, writingDirection: recording.writingDirection)
                guard FileManager.default.fileExists(atPath: videoURL.path(percentEncoded: false)) else {
                    writeStandardError(text: "見本の録画がありません: \(videoURL.path(percentEncoded: false))")
                    return 1
                }
            }
            // 問いの作り方を外側、録画を内側にするのは、PCC を全部の録画のほかのモデルの後に動かすため
            // (PCC でプロセスが落ちても、それより前の組み合わせの報告を全部の録画で残す。documents/DIRECTION.md の 2026-12-01 の行)
            for combination in options.runsRecordings ? qualityCheckCombinations(options: options, apiKeys: apiKeys) : [] {
                let quizGenerationInput = combination.quizGenerationInput
                let quizGenerationModelName = combination.quizGenerationModelName
                let quizEngineMaker = combination.checkAvailabilityAndMakeQuizEngineMaker()
                for recording in sampleReadingRecordings {
                    let writingDirection = recording.writingDirection
                    print(
                        "\(recording.book.id) × \(writingDirection.rawValue) × \(quizGenerationInput.rawValue) × \(quizGenerationModelName) × \(combination.questionPromptCandidate.rawValue) を動かす"
                    )
                    switch quizEngineMaker {
                    case .failure(let unavailableError):
                        report = report.appending(
                            run: skippedQualityCheckRun(
                                bookID: recording.book.id,
                                writingDirection: writingDirection,
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModelName: quizGenerationModelName,
                                questionPromptCandidate: combination.questionPromptCandidate,
                                reason: unavailableError.reason
                            )
                        )
                    case .success(let makeQuizEngine):
                        report = report.appending(
                            run: await qualityCheckRun(
                                bookID: recording.book.id,
                                writingDirection: writingDirection,
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModelName: quizGenerationModelName,
                                questionPromptCandidate: combination.questionPromptCandidate,
                                result: try await runSampleReadingPipeline(
                                    videoURL: qualityCheckRecordingURL(options: options, bookID: recording.book.id, writingDirection: writingDirection),
                                    book: recording.book,
                                    pageTextExtractor: ErrorReportingPageTextExtractor(pageTextExtractor: VisionPageTextExtractor(), writeFailure: { writeStandardError(text: $0) }),
                                    makeQuizEngine: makeQuizEngine,
                                    questionKinds: options.questionKinds,
                                    modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
                                ),
                                gradeQuestion: { question in
                                    guard !options.usesFakeModel else {
                                        return nil
                                    }
                                    return await gradeQuestion(
                                        question: question,
                                        passage: qualityCheckGradingPassage(
                                            bodyPageTexts: sampleReadingCorrectBodyPageTexts(book: recording.book),
                                            evidenceQuote: question.evidenceQuote
                                        ),
                                        graderModel: options.graderModel,
                                        apiKey: apiKeys[options.graderModel],
                                        isGraderModelAvailable: isGraderModelAvailable
                                    )
                                }
                            )
                        )
                    }
                    try writeQualityCheckReport(report: report, outputDirectoryURL: options.outputDirectoryURL)
                }
            }
            for judgementCombination in options.runsJudgementSamples ? qualityCheckJudgementCombinations(options: options, apiKeys: apiKeys) : [] {
                print("答えの判定の見本 × \(judgementCombination.judgementModelName) × \(judgementCombination.judgementPromptCandidate.rawValue) を動かす")
                report = report.appending(judgementRun: await qualityCheckJudgementRun(judgementCombination: judgementCombination, options: options))
                try writeQualityCheckReport(report: report, outputDirectoryURL: options.outputDirectoryURL)
            }
        } catch {
            writeStandardError(text: "品質チェックを続けられません: \(error)")
            return 1
        }
        print(qualityCheckReportText(report: report))
        return 0
    }

    extension QualityCheckReport {
        /// `run` を最後に足し、合格の基準に対する結果を求め直した報告を返す。
        func appending(run: QualityCheckRun) -> QualityCheckReport {
            QualityCheckReport(
                startedDateTime: startedDateTime,
                commitHash: commitHash,
                runs: runs + [run],
                criteriaResults: qualityCheckCriteriaResults(runs: runs + [run]),
                judgementRuns: judgementRuns
            )
        }

        /// `judgementRun` を判定の結果の最後に足した報告を返す。
        func appending(judgementRun: QualityCheckJudgementRun) -> QualityCheckReport {
            QualityCheckReport(
                startedDateTime: startedDateTime,
                commitHash: commitHash,
                runs: runs,
                criteriaResults: criteriaResults,
                judgementRuns: judgementRuns + [judgementRun]
            )
        }
    }

    /// `report` を `outputDirectoryURL` の `report.json` と `report.txt` に上書きで書き出す。同じ報告なら何度呼んでも同じファイルになる。
    func writeQualityCheckReport(report: QualityCheckReport, outputDirectoryURL: URL) throws {
        try qualityCheckReportJSON(report: report).write(to: outputDirectoryURL.appending(path: "report.json"))
        try Data(qualityCheckReportText(report: report).utf8).write(to: outputDirectoryURL.appending(path: "report.txt"))
    }

    /// `text` を改行付きで標準エラーに書く。
    nonisolated func writeStandardError(text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }

    /// `options` の録画のディレクトリにある、見本の本 `bookID` を `writingDirection` の向きで録画したファイルの URL を返す。ファイルがあるかは確かめない。
    func qualityCheckRecordingURL(options: QualityCheckOptions, bookID: String, writingDirection: SampleReadingWritingDirection) -> URL {
        options.recordingsDirectoryURL.appending(path: sampleReadingRecordingFileName(bookID: bookID, writingDirection: writingDirection))
    }
#endif

#if DEBUG
    /// 品質チェックで判定の見本を動かす、判定のモデルと判定の指示の文の候補の組み合わせ 1 つ。
    struct QualityCheckJudgementCombination {
        /// 報告に書くモデルの名前 (`QuizGenerationModel` の生の値か、偽のモデルの時は `qualityCheckFakeModelName`)。
        let judgementModelName: String
        /// 答えを判定するモデルへの指示の文の候補。
        let judgementPromptCandidate: JudgementPromptCandidate
        /// モデルが使えるかを確かめ、使えない時の理由を返す。使える時は nil。組み合わせを動かす直前に呼ぶ
        /// (モデルが使えるかを聞くだけで PCC のモデルを作るため、PCC を聞くのを PCC の番まで遅らせ、それより前の組み合わせの報告を先に書き出す。
        /// 問いを作る組み合わせの `QualityCheckCombination.checkAvailabilityAndMakeQuizEngineMaker` と同じ理由)。
        let checkUnavailableReason: () -> String?
        /// 判定に使う生成器。アプリの判定と同じ `QuizEngine.judgeWithModel` を呼ぶため、アプリと同じ生成器を使う。
        let quizEngine: any QuizEngine
    }

    /// `options` が選んだ、判定の見本を動かす組み合わせを、動かす順 (モデルごと・候補ごと) に返す。
    ///
    /// 偽のモデルの時は、偽のモデル (`PageQuotingQuizEngine`) 1 つを返す (偽のモデルは指示の文を見ないため、候補は配るビルドの候補だけにする)。
    /// 本物のモデルが使えるかは、問いを作る組み合わせと同じ `quizGenerationModelState` で決める (OpenAI と Gemini には `apiKeys` のキーを渡す)。
    func qualityCheckJudgementCombinations(options: QualityCheckOptions, apiKeys: [QuizGenerationModel: String]) -> [QualityCheckJudgementCombination] {
        guard !options.usesFakeModel else {
            return [
                QualityCheckJudgementCombination(
                    judgementModelName: qualityCheckFakeModelName,
                    judgementPromptCandidate: releasedJudgementPromptCandidate,
                    checkUnavailableReason: { nil },
                    quizEngine: PageQuotingQuizEngine()
                )
            ]
        }
        return options.quizGenerationModels.flatMap { quizGenerationModel in
            options.judgementPromptCandidates.map { judgementPromptCandidate in
                QualityCheckJudgementCombination(
                    judgementModelName: quizGenerationModel.rawValue,
                    judgementPromptCandidate: judgementPromptCandidate,
                    checkUnavailableReason: {
                        quizGenerationModelState(
                            quizGenerationModel: quizGenerationModel,
                            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
                            apiKey: apiKeys[quizGenerationModel]
                        )
                        .isModelAvailable ? nil : qualityCheckJudgementModelUnavailableReason
                    },
                    quizEngine: FoundationModelsQuizEngine(
                        quizGenerationModel: quizGenerationModel,
                        // 品質チェックは選んだモデルの出来を測るため、作り直さない
                        fallbackQuizGenerationModel: nil,
                        apiKey: apiKeys[quizGenerationModel],
                        judgementPromptCandidate: judgementPromptCandidate
                    )
                )
            }
        }
    }

    /// 判定のモデルが使えない時に、報告に書く理由。
    let qualityCheckJudgementModelUnavailableReason = "判定のモデルが使えない"

    /// 判定の見本を `judgementCombination` で `options.judgementRepetitions` 回ずつ判定した結果を返す。モデルが使えない時は判定せずに `skipped` を返す。
    ///
    /// 冪等ではない: モデルの判定と所要時間は呼ぶたびに変わる。
    func qualityCheckJudgementRun(judgementCombination: QualityCheckJudgementCombination, options: QualityCheckOptions) async -> QualityCheckJudgementRun {
        if let unavailableReason = judgementCombination.checkUnavailableReason() {
            return QualityCheckJudgementRun(
                judgementModel: judgementCombination.judgementModelName,
                judgementPromptCandidate: judgementCombination.judgementPromptCandidate,
                status: .skipped,
                reason: unavailableReason,
                sampleResults: [],
                judgingSeconds: nil
            )
        }
        let startedInstant = ContinuousClock.now
        let sampleResults = await qualityCheckJudgementSampleResults(
            judgementSamples: judgementSamples,
            repetitions: options.judgementRepetitions,
            judge: { question, answerText in
                try await judgementCombination.quizEngine.judgeWithModel(question: question, answerText: answerText)
            }
        )
        return QualityCheckJudgementRun(
            judgementModel: judgementCombination.judgementModelName,
            judgementPromptCandidate: judgementCombination.judgementPromptCandidate,
            status: .ok,
            reason: nil,
            sampleResults: sampleResults,
            judgingSeconds: (ContinuousClock.now - startedInstant) / .seconds(1)
        )
    }
#endif
