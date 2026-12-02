#if DEBUG
    import CoreGraphics
    import Foundation
    import FoundationModels
    import SwiftData

    /// 品質チェックのコマンドを動かし、プロセスの終了コードを返す。
    ///
    /// 問いの作り方 (入力 × モデル) ごとに、その中で見本の録画 (`sampleReadingRecordings`) ごとに `runSampleReadingPipeline` を動かし (PCC を全部の録画の最後にするため)、
    /// 作った問いを採点役のモデル (`options.graderModel`。偽のモデルの時は採点しない) で採点して、組み合わせが 1 つ終わるたびに
    /// `report.json` と `report.txt` を書き直す (途中でプロセスが落ちても、それまでの結果を残すため)。
    /// 使えない組み合わせは動かさずに理由を書く。OpenAI と Gemini の API キーは環境変数 `OPENAI_API_KEY`・`GEMINI_API_KEY` から読み
    /// (無い時は「API キーが保存されていない」で飛ばす)、値を報告にも出力にも書かない。
    /// 冪等ではない: モデルの出力と所要時間は呼ぶたびに変わり、報告を上書きする。
    /// - Returns: 0 は報告を書き出せた時 (組み合わせが失敗していても 0)、1 は録画を読めない・報告を書き出せない時、2 は引数を読めない時
    func runQualityCheckCommand(arguments: [String]) async -> Int32 {
        let options: QualityCheckOptions
        do {
            options = try qualityCheckOptions(arguments: arguments)
        } catch {
            writeStandardError(text: "\(error)")
            return 2
        }
        // 環境変数から読むのは、キーの値をリポジトリにも引数にも書かずに渡すため (issue #114 の「やること」)
        let apiKeys = qualityCheckAPIKeys(environment: ProcessInfo.processInfo.environment)
        var report = QualityCheckReport(startedDateTime: .now, commitHash: options.commitHash, runs: [], criteriaResults: [])
        let isGraderModelAvailable = quizGenerationModelState(
            quizGenerationModel: options.graderModel,
            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
            apiKey: apiKeys[options.graderModel]
        )
        .isModelAvailable
        do {
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            for recording in sampleReadingRecordings {
                let videoURL = qualityCheckRecordingURL(options: options, bookID: recording.book.id, writingDirection: recording.writingDirection)
                guard FileManager.default.fileExists(atPath: videoURL.path()) else {
                    writeStandardError(text: "見本の録画がありません: \(videoURL.path())")
                    return 1
                }
            }
            // 問いの作り方を外側、録画を内側にするのは、PCC を全部の録画のほかのモデルの後に動かすため
            // (PCC でプロセスが落ちても、それより前の組み合わせの報告を全部の録画で残す。documents/DIRECTION.md の 2026-12-01 の行)
            for combination in qualityCheckCombinations(options: options, apiKeys: apiKeys) {
                let quizGenerationInput = combination.quizGenerationInput
                let quizGenerationModelName = combination.quizGenerationModelName
                let quizEngineMaker = combination.checkAvailabilityAndMakeQuizEngineMaker()
                for recording in sampleReadingRecordings {
                    let writingDirection = recording.writingDirection
                    print("\(recording.book.id) × \(writingDirection.rawValue) × \(quizGenerationInput.rawValue) × \(quizGenerationModelName) を動かす")
                    switch quizEngineMaker {
                    case .failure(let unavailableError):
                        report = report.appending(
                            run: skippedQualityCheckRun(
                                bookID: recording.book.id,
                                writingDirection: writingDirection,
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModelName: quizGenerationModelName,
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
                                result: try await runSampleReadingPipeline(
                                    videoURL: qualityCheckRecordingURL(options: options, bookID: recording.book.id, writingDirection: writingDirection),
                                    book: recording.book,
                                    pageTextExtractor: ErrorReportingPageTextExtractor(pageTextExtractor: VisionPageTextExtractor(), writeFailure: { writeStandardError(text: $0) }),
                                    makeQuizEngine: makeQuizEngine,
                                    // 4 種類の全部で作るのは、問いの種類ごとの出来を同じ録画で比べるため
                                    questionKinds: QuestionKind.allCases,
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
                criteriaResults: qualityCheckCriteriaResults(runs: runs + [run])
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
