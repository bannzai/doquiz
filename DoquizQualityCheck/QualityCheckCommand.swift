#if DEBUG
    import CoreGraphics
    import Foundation
    import FoundationModels
    import SwiftData

    /// 品質チェックのコマンドを動かし、プロセスの終了コードを返す。
    ///
    /// 見本の録画ごと・問いの作り方 (入力 × モデル) ごとに `runSampleReadingPipeline` を動かし、組み合わせが 1 つ終わるたびに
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
        var report = QualityCheckReport(startedDateTime: .now, commitHash: options.commitHash, runs: [])
        do {
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            for recording in SampleReadingWritingDirection.allCases {
                let videoURL = options.recordingsDirectoryURL.appending(path: "sample-reading-\(recording.rawValue).mp4")
                guard FileManager.default.fileExists(atPath: videoURL.path()) else {
                    writeStandardError(text: "見本の録画がありません: \(videoURL.path())")
                    return 1
                }
                for combination in qualityCheckCombinations(options: options, apiKeys: apiKeys) {
                    let quizGenerationInput = combination.quizGenerationInput
                    let quizGenerationModelName = combination.quizGenerationModelName
                    print("\(recording.rawValue) × \(quizGenerationInput.rawValue) × \(quizGenerationModelName) を動かす")
                    switch combination.checkAvailabilityAndMakeQuizEngineMaker() {
                    case .failure(let unavailableReason):
                        report = report.appending(
                            run: skippedQualityCheckRun(
                                recording: recording,
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModelName: quizGenerationModelName,
                                reason: unavailableReason.reason
                            )
                        )
                    case .success(let makeQuizEngine):
                        report = report.appending(
                            run: qualityCheckRun(
                                recording: recording,
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModelName: quizGenerationModelName,
                                result: try await runSampleReadingPipeline(
                                    videoURL: videoURL,
                                    correctPageTexts: sampleReadingPageMarkups.map { sampleReadingCorrectPageText(pageMarkup: $0) },
                                    pageTextExtractor: ErrorReportingPageTextExtractor(pageTextExtractor: VisionPageTextExtractor()),
                                    makeQuizEngine: makeQuizEngine,
                                    // 4 種類の全部で作るのは、問いの種類ごとの出来を同じ録画で比べるため
                                    questionKinds: QuestionKind.allCases,
                                    modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
                                )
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
        /// `run` を最後に足した報告を返す。
        func appending(run: QualityCheckRun) -> QualityCheckReport {
            QualityCheckReport(startedDateTime: startedDateTime, commitHash: commitHash, runs: runs + [run])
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

    /// 本文の抽出に失敗した時に、失敗の説明を標準エラーに書いてから同じ error を投げ直す `PageTextExtractor`。
    ///
    /// ページを足す処理 (`saveCapturedPages`) は抽出の失敗を飛ばして次の画像へ進むため、品質チェックでページが 0 になった時に、
    /// 抽出に失敗したのか本文が空だったのかを出力で見分けるために包む。
    nonisolated struct ErrorReportingPageTextExtractor: PageTextExtractor {
        /// 包む抽出。
        let pageTextExtractor: any PageTextExtractor

        /// `pageTextExtractor` で抽出した本文を返す。失敗した時は説明を標準エラーに書いて、同じ error を投げる。
        func extractPageText(image: CGImage) async throws -> String {
            do {
                return try await pageTextExtractor.extractPageText(image: image)
            } catch {
                writeStandardError(text: "本文の抽出に失敗した: \(error)")
                throw error
            }
        }
    }
#endif
