#if DEBUG
    import Foundation
    import FoundationModels

    /// モデルの利用の上限に当たって止まった時の終了コード。上限が戻ってから同じ引数で続ける実行 (`documents/quality-check-macos.md`) が、
    /// ほかの失敗 (1) と見分けるため、1 と重ならない値にした。
    let qualityCheckCorpusUsageLimitExitCode: Int32 = 3

    /// 本文の一覧 `corpusDirectoryURL` の本文から問いを作り、問い 1 問ごとの結果を `options.outputDirectoryURL` の `corpus-attempts.jsonl` に、
    /// 数の表を `corpus-report.txt` に書き、プロセスの終了コードを返す。
    ///
    /// 問いは読書ごと (`qualityCheckCorpusReadings` の順。`options.corpusReadingLimit` があれば先頭からその数まで) に、指示の文の候補ごと (`options.questionPromptCandidates` の順) に、
    /// `options.corpusQuizGenerationModel` (`options.usesFakeModel` の時は偽のモデル) で、配るビルドと同じ `FoundationModelsQuizEngine.makeQuestions` を通して作る。採点はしない。
    /// OpenAI と Gemini は環境変数の API キー (`qualityCheckAPIKeys`) で、Claude は環境変数のアクセストークン (`qualityCheckClaudeAuthToken`) で呼ぶ。
    /// 1 回に渡す本文の文字数の上限は、`options.corpusCharacterLimit` があればその値、無ければ配るビルドと同じく端末内のモデルの量から決める。
    /// 読書 1 回を終えるたびに、その読書の結果を `corpus-attempts.jsonl` の末尾に足し、`corpus-report.txt` を書き直す
    /// (何時間もかかる実行が途中で止まっても、それまでの結果を残すため)。`corpus-attempts.jsonl` に既に結果のある候補と読書の組は作り直さない
    /// (止まった実行を同じ引数で続けるため。最初から作り直す時は出力先を変える)。作った条件 (`QualityCheckCorpusConditions`) を `corpus-conditions.json` に書き、
    /// 出力先の結果が違う条件で作られている時は、混ぜずに 1 で終わる。
    /// モデルの利用の上限 (`qualityCheckModelUsageLimit`) に当たった時は、その読書と候補の組の結果を書かずに止まる
    /// (上限の後の問いは本文と関係なく失敗するため。同じ引数で続けると、その組から作り直す)。
    /// 読書ごとにすべての候補を作ってから次の読書に進むのは、上限で止まった時に、候補ごとの結果が同じ読書の範囲に揃うようにするため。
    /// 冪等ではない: モデルの出力と秒数は呼ぶたびに変わる。
    /// - Returns: 0 は最後まで作れた時 (問いが失敗していても 0)、1 は本文か出力先の結果を読めない・出力先の結果の条件が違う・選んだモデルが使えない・結果を書き出せない時、
    ///   `qualityCheckCorpusUsageLimitExitCode` はモデルの利用の上限に当たって止まった時
    func runQualityCheckCorpusCommand(options: QualityCheckOptions, corpusDirectoryURL: URL) async -> Int32 {
        let apiKey = qualityCheckAPIKeys(environment: ProcessInfo.processInfo.environment)[options.corpusQuizGenerationModel]
        let claudeLanguageModel = qualityCheckClaudeAuthToken(environment: ProcessInfo.processInfo.environment).flatMap { authToken in
            qualityCheckClaudeLanguageModel(quizGenerationModel: options.corpusQuizGenerationModel, authToken: authToken)
        }
        guard
            options.usesFakeModel
                || {
                    switch options.corpusQuizGenerationModel {
                    // Claude は App Attest でなくアクセストークンで呼ぶため、アプリの App Attest の状態ではなくアクセストークンがあるかで決める
                    case .claudeHaiku, .claudeOpus: claudeLanguageModel != nil
                    case .onDevice, .privateCloudCompute, .openAI, .gemini:
                        quizGenerationModelState(
                            quizGenerationModel: options.corpusQuizGenerationModel,
                            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
                            apiKey: apiKey
                        ).isModelAvailable
                    }
                }()
        else {
            writeStandardError(
                text:
                    "\(options.corpusQuizGenerationModel.rawValue) が使えないため、本文から問いを作れません (端末内のモデル: \(SystemLanguageModel.default.availability)、PCC は開発用の署名をしたビルドだけ、"
                    + "OpenAI と Gemini は OPENAI_API_KEY・GEMINI_API_KEY、Claude は ANTHROPIC_AUTH_TOKEN の環境変数が要る)"
            )
            return 1
        }
        do {
            let readings = try qualityCheckCorpusReadings(
                sources: JSONDecoder().decode([QualityCheckCorpusSource].self, from: Data(contentsOf: corpusDirectoryURL.appending(path: "sources.json"))),
                text: { try String(contentsOf: corpusDirectoryURL.appending(path: "texts/\($0).txt"), encoding: .utf8) },
                questionKinds: options.questionKinds
            )
            .prefix(options.corpusReadingLimit ?? .max)
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            let attemptsURL = options.outputDirectoryURL.appending(path: "corpus-attempts.jsonl")
            let conditionsURL = options.outputDirectoryURL.appending(path: "corpus-conditions.json")
            let characterLimit =
                options.usesFakeModel
                ? qualityCheckCorpusFakeCharacterLimit
                : try options.corpusCharacterLimit
                    ?? pageTextCharacterLimit(onDeviceContextSize: SystemLanguageModel.default.contextSize, quizGenerationModel: options.corpusQuizGenerationModel)
            let conditions = QualityCheckCorpusConditions(
                quizGenerationModel: options.usesFakeModel ? qualityCheckFakeModelName : options.corpusQuizGenerationModel.rawValue,
                commitHash: options.commitHash,
                questionKinds: options.questionKinds,
                characterLimit: characterLimit
            )
            // path() の既定は空白や日本語を %20 の形にし、ファイルがあっても無いと判定する
            if FileManager.default.fileExists(atPath: attemptsURL.path(percentEncoded: false)) {
                let recordedConditions = try? JSONDecoder().decode(QualityCheckCorpusConditions.self, from: Data(contentsOf: conditionsURL))
                guard recordedConditions == conditions else {
                    throw QualityCheckCorpusConditionsMismatchError(recorded: recordedConditions, current: conditions)
                }
            } else {
                try JSONEncoder().encode(conditions).write(to: conditionsURL)
                try Data().write(to: attemptsURL)
            }
            var attempts = try String(contentsOf: attemptsURL, encoding: .utf8)
                .split(separator: "\n")
                .map { try JSONDecoder().decode(QualityCheckCorpusAttempt.self, from: Data($0.utf8)) }
            let reportHeader = [
                "# 本文から作った問いの数",
                "",
                "commit: \(options.commitHash ?? "不明") / OS: \(ProcessInfo.processInfo.operatingSystemVersionString) / モデル: \(conditions.quizGenerationModel) / 1 回に渡す本文: \(characterLimit) 文字まで",
                "",
            ]
            .joined(separator: "\n")
            let attemptsFile = try FileHandle(forWritingTo: attemptsURL)
            defer { try? attemptsFile.close() }
            try attemptsFile.seekToEnd()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            for reading in readings {
                for questionPromptCandidate in options.questionPromptCandidates
                where !attempts.contains(where: { $0.questionPromptCandidate == questionPromptCandidate && $0.readingID == reading.id }) {
                    print("\(reading.id) × \(questionPromptCandidate.rawValue) を動かす")
                    var modelUsageLimit: (resetDate: Date?, debugDescription: String)?
                    let readingAttempts = await qualityCheckCorpusAttempts(
                        reading: reading,
                        questionPromptCandidate: questionPromptCandidate,
                        characterLimit: characterLimit,
                        makeQuestions: { recordQuestionAttempt in
                            if options.usesFakeModel {
                                await makeQualityCheckCorpusFakeQuestions(reading: reading, characterLimit: characterLimit) { recordQuestionAttempt($0, nil) }
                            } else {
                                var questionLanguageModelSession: LanguageModelSession?
                                var quizEngine = FoundationModelsQuizEngine(
                                    quizGenerationModel: options.corpusQuizGenerationModel,
                                    // 品質チェックは選んだモデルの出来を測るため、作り直さない
                                    fallbackQuizGenerationModels: [],
                                    apiKey: apiKey,
                                    questionPromptCandidate: questionPromptCandidate,
                                    recordQuestionAttempt: { questionAttempt in
                                        if case .failed(let error) = questionAttempt, let usageLimit = qualityCheckModelUsageLimit(error: error) {
                                            modelUsageLimit = usageLimit
                                        }
                                        // 問い 1 問ごとに新しいセッションで作り、結果はそのセッションの応答の後に届くため、直前に作ったセッションの数がこの問いの数になる
                                        recordQuestionAttempt(
                                            questionAttempt,
                                            questionLanguageModelSession.map { languageModelSession in
                                                QualityCheckTokenUsage(
                                                    inputTokenCount: languageModelSession.usage.input.totalTokenCount,
                                                    outputTokenCount: languageModelSession.usage.output.totalTokenCount
                                                )
                                            }
                                        )
                                        questionLanguageModelSession = nil
                                    },
                                    // 端末内のモデルの無い Mac でも、上で決めた文字数で本文を区切るため (`pageTextCharacterLimit` は量の半分を上限にする)
                                    onDeviceContextSize: { characterLimit * 2 }
                                )
                                quizEngine.receiveQuestionLanguageModelSession = { questionLanguageModelSession = $0 }
                                if let claudeLanguageModel {
                                    quizEngine.languageModelForQuizGenerationModel = { _, _ in claudeLanguageModel }
                                }
                                // 失敗は問いごとに recordQuestionAttempt で受け取るため、全部の問いが失敗した時に投げるエラーは読まない
                                _ = try? await quizEngine.makeQuestions(
                                    currentReadingPageTexts: [reading.text],
                                    previousReadingPageTexts: [reading.previousText],
                                    questionKinds: reading.questionKinds,
                                    questionGuidance: nil
                                )
                            }
                        }
                    )
                    if let modelUsageLimit {
                        writeStandardError(
                            text:
                                "モデルの利用の上限に当たったため止めます。\(reading.id) × \(questionPromptCandidate.rawValue) の結果は書かず、次の実行で作り直します (上限が戻る日時: \(modelUsageLimit.resetDate.map { $0.ISO8601Format() } ?? "不明")、モデルの説明: \(modelUsageLimit.debugDescription))"
                        )
                        return qualityCheckCorpusUsageLimitExitCode
                    }
                    try attemptsFile.write(contentsOf: readingAttempts.map { try encoder.encode($0) + Data("\n".utf8) }.reduce(Data(), +))
                    attempts += readingAttempts
                    try Data((reportHeader + qualityCheckCorpusReportText(attempts: attempts)).utf8).write(to: options.outputDirectoryURL.appending(path: "corpus-report.txt"))
                }
            }
            try Data((reportHeader + qualityCheckCorpusReportText(attempts: attempts)).utf8).write(to: options.outputDirectoryURL.appending(path: "corpus-report.txt"))
            print(reportHeader + qualityCheckCorpusReportText(attempts: attempts))
            return 0
        } catch {
            writeStandardError(text: "本文から問いを作るのを続けられません: \(error)")
            return 1
        }
    }
#endif
