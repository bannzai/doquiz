#if DEBUG
    import Foundation
    import FoundationModels

    /// 本文の一覧 `corpusDirectoryURL` の本文から問いを作り、問い 1 問ごとの結果を `options.outputDirectoryURL` の `corpus-attempts.jsonl` に、
    /// 数の表を `corpus-report.txt` に書き、プロセスの終了コードを返す。
    ///
    /// 問いは指示の文の候補ごと (`options.questionPromptCandidates` の順) に、読書ごと (`qualityCheckCorpusReadings` の順。`options.corpusReadingLimit` があれば先頭からその数まで) に、
    /// `options.corpusQuizGenerationModel` (`options.usesFakeModel` の時は偽のモデル) で、配るビルドと同じ `FoundationModelsQuizEngine.makeQuestions` を通して作る。採点はしない。
    /// 読書 1 回を終えるたびに、その読書の結果を `corpus-attempts.jsonl` の末尾に足し、`corpus-report.txt` を書き直す
    /// (何時間もかかる実行が途中で止まっても、それまでの結果を残すため)。`corpus-attempts.jsonl` に既に結果のある候補と読書の組は作り直さない
    /// (止まった実行を同じ引数で続けるため。最初から作り直す時は出力先を変える)。作った条件 (`QualityCheckCorpusConditions`) を `corpus-conditions.json` に書き、
    /// 出力先の結果が違う条件で作られている時は、混ぜずに 1 で終わる。
    /// 冪等ではない: モデルの出力と秒数は呼ぶたびに変わる。
    /// - Returns: 0 は最後まで作れた時 (問いが失敗していても 0)、1 は本文か出力先の結果を読めない・出力先の結果の条件が違う・選んだモデルが使えない・結果を書き出せない時
    func runQualityCheckCorpusCommand(options: QualityCheckOptions, corpusDirectoryURL: URL) async -> Int32 {
        guard
            options.usesFakeModel
                || quizGenerationModelState(
                    quizGenerationModel: options.corpusQuizGenerationModel,
                    isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
                    apiKey: nil
                ).isModelAvailable
        else {
            writeStandardError(
                text: "\(options.corpusQuizGenerationModel.rawValue) が使えないため、本文から問いを作れません (端末内のモデル: \(SystemLanguageModel.default.availability)、PCC は開発用の署名をしたビルドだけ)"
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
            let conditions = QualityCheckCorpusConditions(
                quizGenerationModel: options.usesFakeModel ? qualityCheckFakeModelName : options.corpusQuizGenerationModel.rawValue,
                commitHash: options.commitHash,
                questionKinds: options.questionKinds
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
            let characterLimit =
                options.usesFakeModel
                ? qualityCheckCorpusFakeCharacterLimit
                : try pageTextCharacterLimit(onDeviceContextSize: SystemLanguageModel.default.contextSize, quizGenerationModel: options.corpusQuizGenerationModel)
            let reportHeader = [
                "# 本文から作った問いの数",
                "",
                "commit: \(options.commitHash ?? "不明") / OS: \(ProcessInfo.processInfo.operatingSystemVersionString) / モデル: \(conditions.quizGenerationModel)",
                "",
            ]
            .joined(separator: "\n")
            let attemptsFile = try FileHandle(forWritingTo: attemptsURL)
            defer { try? attemptsFile.close() }
            try attemptsFile.seekToEnd()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            for questionPromptCandidate in options.questionPromptCandidates {
                for reading in readings where !attempts.contains(where: { $0.questionPromptCandidate == questionPromptCandidate && $0.readingID == reading.id }) {
                    print("\(reading.id) × \(questionPromptCandidate.rawValue) を動かす")
                    let readingAttempts = await qualityCheckCorpusAttempts(
                        reading: reading,
                        questionPromptCandidate: questionPromptCandidate,
                        characterLimit: characterLimit,
                        makeQuestions: { recordQuestionAttempt in
                            if options.usesFakeModel {
                                await makeQualityCheckCorpusFakeQuestions(reading: reading, characterLimit: characterLimit, recordQuestionAttempt: recordQuestionAttempt)
                            } else {
                                // 失敗は問いごとに recordQuestionAttempt で受け取るため、全部の問いが失敗した時に投げるエラーは読まない
                                _ = try? await FoundationModelsQuizEngine(
                                    quizGenerationModel: options.corpusQuizGenerationModel,
                                    questionPromptCandidate: questionPromptCandidate,
                                    recordQuestionAttempt: recordQuestionAttempt
                                )
                                .makeQuestions(
                                    currentReadingPageTexts: [reading.text],
                                    previousReadingPageTexts: [reading.previousText],
                                    questionKinds: reading.questionKinds,
                                    questionGuidance: nil
                                )
                            }
                        }
                    )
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
