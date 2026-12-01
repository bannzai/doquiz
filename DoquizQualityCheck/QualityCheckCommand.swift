#if DEBUG
    import CoreGraphics
    import Foundation
    import FoundationModels
    import SwiftData

    /// 品質チェックのコマンドの引数を読んだ値。
    struct QualityCheckOptions {
        /// 見本の録画 (`sample-reading-<書き方の向き>.mp4`) を置いたディレクトリ。
        var recordingsDirectoryURL = URL(filePath: "DoquizTests/SampleReadingRecordings")
        /// 報告 (`report.json`・`report.txt`) を書き出すディレクトリ。
        var outputDirectoryURL = URL(filePath: "tmp/quality-check")
        /// true の時は本物のモデルを使わず、偽のモデル (`PageQuotingQuizEngine`) で本文の文字列の入力だけを動かす (CI で使う)。
        var usesFakeModel = false
        /// 動かすモデル。既定は全部。PCC を最後にするのは、PCC が使えない環境で失敗しても、ほかのモデルの結果を先に報告に残すため。
        var quizGenerationModels: [QuizGenerationModel] = [.onDevice, .openAI, .gemini, .privateCloudCompute]
        /// 報告に書く commit。
        var commitHash: String?
    }

    /// `arguments` (コマンドの引数。実行ファイルの名前を除く) を読んで返す。読めない引数がある時は、その説明を投げる。
    ///
    /// - `--recordings <ディレクトリ>`: 見本の録画のディレクトリ (既定はリポジトリの根から動かす時の `DoquizTests/SampleReadingRecordings`)
    /// - `--output <ディレクトリ>`: 報告を書き出すディレクトリ (既定は git 管理外の `tmp/quality-check`)
    /// - `--fake-model`: 偽のモデルで動かす
    /// - `--models <名前,…>`: 動かすモデルを `QuizGenerationModel` の生の値で絞る (例: `onDevice,privateCloudCompute`)
    /// - `--commit <hash>`: 報告に書く commit
    func qualityCheckOptions(arguments: [String]) throws -> QualityCheckOptions {
        var options = QualityCheckOptions()
        var restArguments = arguments[...]
        while let argument = restArguments.popFirst() {
            switch argument {
            case "--fake-model":
                options.usesFakeModel = true
            case "--recordings", "--output", "--models", "--commit":
                guard let value = restArguments.popFirst() else {
                    throw QualityCheckArgumentError(description: "\(argument) の値がありません")
                }
                switch argument {
                case "--recordings":
                    options.recordingsDirectoryURL = URL(filePath: value)
                case "--output":
                    options.outputDirectoryURL = URL(filePath: value)
                case "--models":
                    options.quizGenerationModels = try value.split(separator: ",").map { name in
                        guard let quizGenerationModel = QuizGenerationModel(rawValue: String(name)) else {
                            throw QualityCheckArgumentError(description: "知らないモデルです: \(name)")
                        }
                        return quizGenerationModel
                    }
                default:
                    options.commitHash = value
                }
            default:
                throw QualityCheckArgumentError(description: "知らない引数です: \(argument)")
            }
        }
        return options
    }

    /// コマンドの引数を読めなかったことを表す error。
    struct QualityCheckArgumentError: Error, CustomStringConvertible {
        /// 読めなかった理由。
        let description: String
    }

    /// 品質チェックのコマンドを動かし、プロセスの終了コードを返す。
    ///
    /// 見本の録画ごと・問いの作り方 (入力 × モデル) ごとに `runSampleReadingPipeline` を動かし、組み合わせが 1 つ終わるたびに
    /// `report.json` と `report.txt` を書き直す (途中でプロセスが落ちても、それまでの結果を残すため)。
    /// 使えない組み合わせは動かさずに理由を書く。OpenAI と Gemini の API キーは渡さないため、外部の LLM はいつも「API キーが保存されていない」で飛ばす
    /// (キーを bannzai-mbp-3 に渡す決まりが無いため。`documents/quality-check-macos.md`)。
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
        var report = QualityCheckReport(startedDateTime: .now, commitHash: options.commitHash, runs: [])
        do {
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            for recording in SampleReadingWritingDirection.allCases {
                let videoURL = options.recordingsDirectoryURL.appending(path: "sample-reading-\(recording.rawValue).mp4")
                guard FileManager.default.fileExists(atPath: videoURL.path()) else {
                    writeStandardError(text: "見本の録画がありません: \(videoURL.path())")
                    return 1
                }
                for (quizGenerationInput, quizGenerationModelName, makeQuizEngine) in qualityCheckCombinations(options: options) {
                    print("\(recording.rawValue) × \(quizGenerationInput.rawValue) × \(quizGenerationModelName) を動かす")
                    switch makeQuizEngine() {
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

    /// `options` が選んだ、動かす問いの作り方 (入力・報告に書くモデルの名前・生成器の作り方) を、動かす順に返す。
    ///
    /// 偽のモデルの時は、本文の文字列の入力 1 つだけを返す (偽のモデルは入力を見分けないため)。
    /// 本物のモデルの時は、モデルごと (`options.quizGenerationModels` の順)・入力ごとに返す。生成器の作り方は、その組み合わせを動かす直前に呼ぶ
    /// (モデルが使えるかを聞くだけで PCC のモデルを作るため、PCC を聞くのを PCC の番まで遅らせ、それより前の組み合わせの報告を先に書き出す)。
    /// 使えない組み合わせの作り方は、生成器の代わりに理由 (`QuizGenerationUnavailableError`) を返す。
    /// 端末内のモデルが使えるかは実物の値 (`SystemLanguageModel.default.isAvailable`) で決め、OpenAI と Gemini には API キーを渡さない。
    func qualityCheckCombinations(options: QualityCheckOptions) -> [(QuizGenerationInput, String, () -> Result<([CGImage]) -> any QuizEngine, QuizGenerationUnavailableError>)] {
        guard !options.usesFakeModel else {
            return [(.pageText, qualityCheckFakeModelName, { .success({ _ in PageQuotingQuizEngine() }) })]
        }
        return options.quizGenerationModels.flatMap { quizGenerationModel in
            QuizGenerationInput.allCases.map { quizGenerationInput in
                (
                    quizGenerationInput, quizGenerationModel.rawValue,
                    {
                        let quizGenerationModelState = quizGenerationModelState(
                            quizGenerationModel: quizGenerationModel,
                            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
                            apiKey: nil
                        )
                        if let unavailableReason = quizGenerationUnavailableReason(
                            quizGenerationInput: quizGenerationInput,
                            quizGenerationModel: quizGenerationModel,
                            isModelAvailable: quizGenerationModelState.isModelAvailable,
                            acceptsImages: quizGenerationModelState.acceptsImages
                        ) {
                            return .failure(QuizGenerationUnavailableError(reason: unavailableReason))
                        }
                        return .success({ capturedPageImages in
                            FoundationModelsQuizEngine(
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModel: quizGenerationModel,
                                currentReadingPageImages: capturedPageImages
                            )
                        })
                    }
                )
            }
        }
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
