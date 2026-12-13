#if DEBUG
    import CoreGraphics
    import Foundation
    import SwiftData

    /// 実機から送られたフィードバック (`Feedback`) の動画から、問いを作り直した報告。Mac の品質チェックのアプリが `feedback-report.json` に書く。
    nonisolated struct FeedbackReplayReport: Codable, Equatable {
        /// 作り直した日時。
        let replayedDateTime: Date
        /// 報告に書く commit。
        let commitHash: String?
        /// 送られたフィードバックの中身。作り直した本文・問いと並べて読むため、そのまま入れる。
        let feedback: Feedback
        /// 問いの作り方ごとの、作り直した結果。動かした順。
        let runs: [FeedbackReplayRun]
    }

    /// 問いの作り方 1 つで、フィードバックの動画から問いを作り直した結果。
    nonisolated struct FeedbackReplayRun: Codable, Equatable {
        /// 問いを作る時の入力 (`QuizGenerationInput` の生の値)。
        let quizGenerationInput: String
        /// 問いを作ったモデルの名前 (`QuizGenerationModel` の生の値か、偽のモデルの名前)。
        let quizGenerationModelName: String
        /// 問いを作る指示の文の候補 (`QuestionPromptCandidate` の生の値)。
        let questionPromptCandidate: String
        /// 動かさなかった理由 (モデルが使えない等)。動かした時は nil。
        let skippedReason: String?
        /// 動画から抽出し直した本文。取り込んだ順。動かさなかった時は空。
        let pages: [FeedbackPage]
        /// 作り直した問い (検査を通った問い)。作った順。答えは空。
        let questions: [FeedbackQuestion]
        /// モデルが返したが検査で捨てた問いと、捨てた理由 (`QuestionRejectionReason` の説明)。捨てた順。
        let rejectedQuestions: [FeedbackReplayRejectedQuestion]
        /// 問い 1 問ごとの、モデルが問いを返せなかった時の error の説明。失敗した順。ほかの問いを作れた時も入る。
        let questionAttemptErrors: [String]
        /// 問いを作れなかった時の error の説明。作れた時と、動かさなかった時は nil。
        let questionMakingError: String?
    }

    /// 作り直した時に、検査で捨てた問い 1 つ。
    nonisolated struct FeedbackReplayRejectedQuestion: Codable, Equatable {
        /// 捨てた問い。
        let question: FeedbackQuestion
        /// 捨てた理由。
        let rejectionReason: String
    }

    /// フィードバック `feedback` の動画 `videoURL` を、アプリの取り込みの後の処理 (`runRecordedReadingPipeline`) に通して問いを作り直し、結果を返す。
    ///
    /// 本の名前・出題する問いの種類・問いの作り方の指示は、フィードバックに入っている本の出題の設定を使い、前の読書の本文は、同じ本の前の読書の記録にして渡す
    /// (端末で問いを作った時の入力に近づけるため。設定が違いうる時は `Feedback.questionKinds`)。
    /// 問いの種類の生の値のうち、このビルドが知らないものは除く。保存先には `modelContext` (呼び出し側は、端末に書き込まないメモリ内の保存先を渡す) を使う。
    /// 冪等ではない: モデルの出力は呼ぶたびに変わり、呼ぶたびに本と読書の記録を 1 件ずつ作る。
    /// - Throws: 動画を読めない時と、保存先に書けない時。問いを作れなかった時は投げずに `questionMakingError` に入れて返す
    func replayFeedback(
        feedback: Feedback,
        videoURL: URL,
        quizGenerationInput: String,
        quizGenerationModelName: String,
        questionPromptCandidate: String,
        pageTextExtractor: any PageTextExtractor,
        makeQuizEngine: (_ capturedPageImages: [CGImage], _ recordQuestionAttempt: @escaping (QuestionAttempt) -> Void) -> any QuizEngine,
        modelContext: ModelContext
    ) async throws -> FeedbackReplayRun {
        let book = Book(
            id: UUID(),
            createdDateTime: .now,
            title: feedback.bookTitle,
            questionKinds: feedback.questionKinds.compactMap(QuestionKind.init(rawValue:)),
            questionGuidance: feedback.questionGuidance
        )
        modelContext.insert(book)
        // 始めた日時は、この後に作る読書の記録より前であればよい (前の読書かは始めた日時で見分ける)。
        let previousReadingSession = ReadingSession(id: UUID(), startedDateTime: .distantPast, endedDateTime: .distantPast, book: book)
        modelContext.insert(previousReadingSession)
        for (index, pageText) in feedback.previousReadingPageTexts.enumerated() {
            modelContext.insert(
                CapturedPage(
                    id: UUID(),
                    capturedDateTime: previousReadingSession.startedDateTime.addingTimeInterval(TimeInterval(index)),
                    text: pageText,
                    readingSession: previousReadingSession
                )
            )
        }
        let recordedReading = try await runRecordedReadingPipeline(
            videoURL: videoURL,
            book: book,
            pageTextExtractor: pageTextExtractor,
            makeQuizEngine: makeQuizEngine,
            modelContext: modelContext
        )
        return FeedbackReplayRun(
            quizGenerationInput: quizGenerationInput,
            quizGenerationModelName: quizGenerationModelName,
            questionPromptCandidate: questionPromptCandidate,
            skippedReason: nil,
            pages: recordedReading.readingSession.capturedPages
                .sorted { $0.capturedDateTime < $1.capturedDateTime }
                .map { FeedbackPage(capturedDateTime: $0.capturedDateTime, text: $0.text) },
            questions: recordedReading.questions.map(feedbackReplayQuestion(question:)),
            rejectedQuestions: recordedReading.questionAttempts.compactMap { questionAttempt in
                guard case .rejected(let question, let rejectionReason) = questionAttempt else {
                    return nil
                }
                return FeedbackReplayRejectedQuestion(question: feedbackReplayQuestion(question: question), rejectionReason: String(describing: rejectionReason))
            },
            questionAttemptErrors: recordedReading.questionAttempts.compactMap { questionAttempt in
                guard case .failed(let error) = questionAttempt else {
                    return nil
                }
                return String(describing: error)
            },
            questionMakingError: recordedReading.questionMakingError.map { String(describing: $0) }
        )
    }

    /// 作り直した問い `question` を、フィードバックの問いと同じ形にして返す。作り直した問いには答えが無いため、答えは空。
    func feedbackReplayQuestion(question: Question) -> FeedbackQuestion {
        FeedbackQuestion(
            kind: question.kind.rawValue,
            text: question.text,
            choices: question.choices,
            modelAnswer: question.modelAnswer,
            evidenceQuote: question.evidenceQuote,
            answers: []
        )
    }

    /// フィードバックのディレクトリ `directoryURL` (zip を展開したもの) の中身を読んで、フィードバックと動画のファイルを返す。動画が無い時は nil。
    ///
    /// zip を展開すると、`directoryURL` の下に 1 つのディレクトリ (`feedbackDirectoryName` の名前) ができる。`directoryURL` の直下に JSON があればそれを、
    /// 無ければ直下のディレクトリの中の JSON を読む (zip と、展開したディレクトリのどちらを渡されても読むため)。
    /// - Throws: JSON が無い時と読めない時
    nonisolated func loadFeedbackDirectory(directoryURL: URL) throws -> (feedback: Feedback, videoURL: URL?) {
        guard
            let feedbackDirectoryURL = (
                [directoryURL]
                    // 直下を読めない時は、直下のディレクトリが無いものとして `directoryURL` だけを探す (無ければ下で JSON が無いとして投げる)
                    + ((try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                    .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                    .sorted { $0.lastPathComponent < $1.lastPathComponent }
            ).first(where: {
                FileManager.default.fileExists(atPath: $0.appending(path: feedbackJSONFileName).path(percentEncoded: false))
            })
        else {
            throw FeedbackReplayError(description: "\(feedbackJSONFileName) がありません: \(directoryURL.path(percentEncoded: false))")
        }
        let videoURL = feedbackDirectoryURL.appending(path: feedbackVideoFileName)
        return (
            feedback: try decodeFeedback(data: try Data(contentsOf: feedbackDirectoryURL.appending(path: feedbackJSONFileName))),
            videoURL: FileManager.default.fileExists(atPath: videoURL.path(percentEncoded: false)) ? videoURL : nil
        )
    }

    /// フィードバックから問いを作り直せなかったことを表す error。
    nonisolated struct FeedbackReplayError: Error, CustomStringConvertible {
        /// 作り直せなかった理由。
        let description: String
    }

    /// `report` を人が読む文にして返す。フィードバックに入っていた本文・問いと、作り直した本文・問いを、ページと問いの順に並べる。
    nonisolated func feedbackReplayReportText(report: FeedbackReplayReport) -> String {
        let feedback = report.feedback
        var lines = [
            "フィードバックから問いを作り直した報告",
            "本: \(feedback.bookTitle)",
            "アプリ: \(feedback.appVersion) (\(feedback.buildNumber)) / \(feedback.osVersion)",
            "ボタンを押した時の、問いを作る指示の文の候補: \(feedback.questionPromptCandidate) / 答えを判定する指示の文の候補: \(feedback.judgementPromptCandidate)",
            "ボタンを押した時の、出題する問いの種類: \(feedback.questionKinds.joined(separator: ",")) / 問いの作り方の指示: \(feedback.questionGuidance ?? "なし")",
            "メモ: \(feedback.memo.isEmpty ? "なし" : feedback.memo)",
            "ボタンを押した問い: \(feedback.pressedQuestionIndex.map { "\($0 + 1) 問目" } ?? "選ばずに押した")",
            "前の読書の本文: \(feedback.previousReadingPageTexts.count) ページ (中身は feedback-report.json の previousReadingPageTexts)",
            "",
            "## フィードバックの本文 (\(feedback.pages.count) ページ)",
        ]
        lines += feedback.pages.enumerated().map { "\($0.offset + 1). \($0.element.text)" }
        lines += ["", "## フィードバックの問い (\(feedback.questions.count) 問)"]
        lines += feedback.questions.enumerated().flatMap { index, question in
            feedbackReplayQuestionLines(question: question, number: index + 1, isPressed: index == feedback.pressedQuestionIndex)
        }
        for run in report.runs {
            lines += [
                "",
                "## 作り直した結果: \(run.quizGenerationInput) × \(run.quizGenerationModelName) × \(run.questionPromptCandidate)",
            ]
            if let skippedReason = run.skippedReason {
                lines.append("動かさなかった: \(skippedReason)")
                continue
            }
            lines.append("本文 \(run.pages.count) ページ (フィードバックは \(feedback.pages.count) ページ)")
            lines += (0..<max(run.pages.count, feedback.pages.count)).map { index in
                let pageText = run.pages.indices.contains(index) ? run.pages[index].text : "(作り直した本文に無い)"
                let feedbackPageText = feedback.pages.indices.contains(index) ? feedback.pages[index].text : "(フィードバックに無い)"
                return "\(index + 1). \(pageText == feedbackPageText ? "同じ" : "違う"): \(pageText)\n   フィードバック: \(feedbackPageText)"
            }
            lines.append("問い \(run.questions.count) 問")
            lines += run.questions.enumerated().flatMap { index, question in
                feedbackReplayQuestionLines(question: question, number: index + 1, isPressed: false)
            }
            lines += run.rejectedQuestions.map { "捨てた問い (\($0.rejectionReason)): \($0.question.text)" }
            lines += run.questionAttemptErrors.map { "モデルが問いを返せなかった: \($0)" }
            if let questionMakingError = run.questionMakingError {
                lines.append("問いを作れなかった: \(questionMakingError)")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 問い `question` を、報告の何行かにして返す。`number` は 1 から数えた問いの番号、`isPressed` はボタンを押した問いか。
    nonisolated func feedbackReplayQuestionLines(question: FeedbackQuestion, number: Int, isPressed: Bool) -> [String] {
        [
            "\(number). [\(question.kind)]\(isPressed ? " ← ボタンを押した問い" : "") \(question.text)",
            "   選択肢: \(question.choices.isEmpty ? "なし" : question.choices.joined(separator: " / "))",
            "   模範の答え: \(question.modelAnswer)",
            "   根拠の引用: \(question.evidenceQuote)",
        ]
            + question.answers.map { "   答え: \($0.text) (\($0.isCorrect ? "合っている" : "合っていない"))" }
    }

    /// `report` を `outputDirectoryURL` の `feedback-report.json` と `feedback-report.txt` に上書きで書き出す。同じ報告なら何度呼んでも同じファイルになる。
    nonisolated func writeFeedbackReplayReport(report: FeedbackReplayReport, outputDirectoryURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: outputDirectoryURL.appending(path: "feedback-report.json"))
        try Data(feedbackReplayReportText(report: report).utf8).write(to: outputDirectoryURL.appending(path: "feedback-report.txt"))
    }
#endif
