#if DEBUG
    import Foundation
    import SwiftData

    /// 実機から送られたフィードバックのファイル `feedbackURL` (zip か、展開したディレクトリ) の動画から、`options` が選んだ問いの作り方ごとに問いを作り直し、
    /// 組み合わせが 1 つ終わるたびに `options.outputDirectoryURL` の `feedback-report.json` と `feedback-report.txt` を書き直す。プロセスの終了コードを返す。
    ///
    /// zip は一時ディレクトリに展開し、終わる時に消す (本のページの動画を残さないため)。
    /// フィードバックに動画が無い時は、問いを作り直さずに、どの組み合わせも理由を書いて飛ばす (フィードバックの本文と問いは報告に出す)。
    /// 冪等ではない: モデルの出力は呼ぶたびに変わり、報告を上書きする。
    /// - Returns: 0 は報告を書き出せた時 (組み合わせが失敗していても 0)、1 はフィードバックを読めない・報告を書き出せない時
    func runFeedbackReplayCommand(feedbackURL: URL, options: QualityCheckOptions, apiKeys: [QuizGenerationModel: String]) async -> Int32 {
        // 呼ぶたびに別の名前にするのは、渡された zip や、ほかの実行が展開したものと重ならないため。
        let unpackedDirectoryURL = URL.temporaryDirectory.appending(path: "doquiz-feedback-replay-\(UUID().uuidString)")
        // zip を渡されていない時と、展開する前に失敗した時は無い。
        defer { try? FileManager.default.removeItem(at: unpackedDirectoryURL) }
        do {
            try FileManager.default.createDirectory(at: options.outputDirectoryURL, withIntermediateDirectories: true)
            let feedbackDirectory = try loadFeedbackDirectory(
                directoryURL: try unpackedFeedbackDirectoryURL(feedbackURL: feedbackURL, unpackedDirectoryURL: unpackedDirectoryURL)
            )
            var report = FeedbackReplayReport(replayedDateTime: .now, commitHash: options.commitHash, feedback: feedbackDirectory.feedback, runs: [])
            for combination in qualityCheckCombinations(options: options, apiKeys: apiKeys) {
                print("フィードバック × \(combination.quizGenerationInput.rawValue) × \(combination.quizGenerationModelName) × \(combination.questionPromptCandidate.rawValue) を動かす")
                let skippedRun = { (reason: String) in
                    FeedbackReplayRun(
                        quizGenerationInput: combination.quizGenerationInput.rawValue,
                        quizGenerationModelName: combination.quizGenerationModelName,
                        questionPromptCandidate: combination.questionPromptCandidate.rawValue,
                        skippedReason: reason,
                        pages: [],
                        questions: [],
                        rejectedQuestions: [],
                        questionAttemptErrors: [],
                        questionMakingError: nil
                    )
                }
                let run: FeedbackReplayRun
                if let videoURL = feedbackDirectory.videoURL {
                    switch combination.checkAvailabilityAndMakeQuizEngineMaker() {
                    case .failure(let unavailableError):
                        run = skippedRun(unavailableError.reason)
                    case .success(let makeQuizEngine):
                        run = try await replayFeedback(
                            feedback: feedbackDirectory.feedback,
                            videoURL: videoURL,
                            quizGenerationInput: combination.quizGenerationInput.rawValue,
                            quizGenerationModelName: combination.quizGenerationModelName,
                            questionPromptCandidate: combination.questionPromptCandidate.rawValue,
                            pageTextExtractor: ErrorReportingPageTextExtractor(pageTextExtractor: VisionPageTextExtractor(), writeFailure: { writeStandardError(text: $0) }),
                            makeQuizEngine: makeQuizEngine,
                            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
                        )
                    }
                } else {
                    run = skippedRun(feedbackReplayNoVideoReason)
                }
                report = FeedbackReplayReport(
                    replayedDateTime: report.replayedDateTime,
                    commitHash: report.commitHash,
                    feedback: report.feedback,
                    runs: report.runs + [run]
                )
                try writeFeedbackReplayReport(report: report, outputDirectoryURL: options.outputDirectoryURL)
            }
            print(feedbackReplayReportText(report: report))
            return 0
        } catch {
            writeStandardError(text: "フィードバックから問いを作り直せません: \(error)")
            return 1
        }
    }

    /// フィードバックに動画が入っていない時に、報告に書く飛ばした理由。
    let feedbackReplayNoVideoReason = "フィードバックに読書の動画が入っていない"

    /// フィードバックのファイル `feedbackURL` がディレクトリならそのまま、zip なら `unpackedDirectoryURL` に展開して `unpackedDirectoryURL` を返す。
    ///
    /// `unpackedDirectoryURL` には、まだ無いディレクトリを渡す (前に展開した JSON を読み違えないため)。
    /// 展開には macOS の `ditto` を使う (iOS の `NSFileCoordinator` が作る zip を、追加の依存無しで展開できるため)。
    /// - Throws: `feedbackURL` が無い時と、展開に失敗した時
    func unpackedFeedbackDirectoryURL(feedbackURL: URL, unpackedDirectoryURL: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: feedbackURL.path(percentEncoded: false), isDirectory: &isDirectory) else {
            throw FeedbackReplayError(description: "フィードバックのファイルがありません: \(feedbackURL.path(percentEncoded: false))")
        }
        guard !isDirectory.boolValue else {
            return feedbackURL
        }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", feedbackURL.path(percentEncoded: false), unpackedDirectoryURL.path(percentEncoded: false)]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw FeedbackReplayError(description: "フィードバックのファイルを展開できません (ditto の終了コード \(process.terminationStatus)): \(feedbackURL.path(percentEncoded: false))")
        }
        return unpackedDirectoryURL
    }
#endif
