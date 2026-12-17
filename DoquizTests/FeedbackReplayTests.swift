import Foundation
import FoundationModels
import SwiftData
import Testing

@testable import Doquiz

/// テストのための、フィードバックの中身を返す。本文と問いは、このテストのために書いたもの。
/// - Parameters:
///   - pageTexts: フィードバックに入れる本文。取り込んだ順
///   - pressedQuestionIndex: ボタンを押した問いの番号 (0 から)
private func makeTestFeedback(pageTexts: [String], pressedQuestionIndex: Int?) -> Feedback {
    let createdDateTime = Date(timeIntervalSince1970: 1_000_000)
    return Feedback(
        createdDateTime: createdDateTime,
        memo: "選択肢が本文と合わない",
        appVersion: "1.0",
        buildNumber: "12",
        osVersion: "27.0",
        questionPromptCandidate: "original",
        judgementPromptCandidate: "original",
        bookTitle: "見本の本",
        // このビルドが知らない種類の生の値 (`unknownKind`) は、作り直す時に除く
        questionKinds: ["written", "unknownKind"],
        questionGuidance: "場面の順序を問う",
        readingStartedDateTime: createdDateTime.addingTimeInterval(-600),
        readingEndedDateTime: createdDateTime.addingTimeInterval(-60),
        pressedQuestionIndex: pressedQuestionIndex,
        previousReadingPageTexts: ["前の読書の 1 ページ目", "前の読書の 2 ページ目"],
        pages: pageTexts.enumerated().map { FeedbackPage(capturedDateTime: createdDateTime.addingTimeInterval(TimeInterval(-500 + $0.offset)), text: $0.element) },
        questions: [
            FeedbackQuestion(
                kind: "comprehension",
                text: "岬で鳴ったものは何か",
                choices: ["霧笛", "鐘", "汽笛", "太鼓"],
                modelAnswer: "霧笛",
                evidenceQuote: "霧笛が鳴った",
                answers: [FeedbackAnswer(answeredDateTime: createdDateTime.addingTimeInterval(-30), text: "鐘", isCorrect: false)]
            ),
            FeedbackQuestion(kind: "written", text: "主人公は何をしたか", choices: [], modelAnswer: "灯台に登った", evidenceQuote: "灯台に登った", answers: []),
        ]
    )
}

/// 作り直した問いの結果を、テストのために返す。
/// - Parameters:
///   - pageTexts: 作り直した本文。取り込んだ順
///   - skippedReason: 動かさなかった理由
private func makeTestReplayRun(pageTexts: [String], skippedReason: String?) -> FeedbackReplayRun {
    FeedbackReplayRun(
        quizGenerationInput: "pageText",
        quizGenerationModelName: "fake",
        questionPromptCandidate: "original",
        skippedReason: skippedReason,
        pages: pageTexts.map { FeedbackPage(capturedDateTime: Date(timeIntervalSince1970: 2_000_000), text: $0) },
        questions: [FeedbackQuestion(kind: "written", text: "作り直した問い", choices: [], modelAnswer: "答え", evidenceQuote: "引用", answers: [])],
        rejectedQuestions: [
            FeedbackReplayRejectedQuestion(
                question: FeedbackQuestion(kind: "written", text: "捨てた問い", choices: [], modelAnswer: "答え", evidenceQuote: "本文に無い引用", answers: []),
                rejectionReason: "evidenceQuoteNotInText"
            )
        ],
        questionAttemptErrors: ["1 問だけの失敗"],
        questionMakingError: nil
    )
}

/// 受け取った前の読書の本文と出題の設定を `recordInput` に渡し、問いを返さない偽の `QuizEngine`。作り直す時に、フィードバックの中身が問いを作る入力に届くことを確かめるために使う。
private struct InputRecordingQuizEngine: QuizEngine {
    /// 端末内のモデルが使えるか。問いの段まで進めるため、使えることにする。
    let availability = SystemLanguageModel.Availability.available
    /// 前の読書の本文・問いの種類・問いの作り方の指示を受け取る。
    let recordInput: (_ previousReadingPageTexts: [String], _ questionKinds: [QuestionKind], _ questionGuidance: String?) -> Void

    /// 受け取った値を `recordInput` に渡し、問いを返さない。
    func makeQuestions(currentReadingPageTexts: [String], previousReadingPageTexts: [String], questionKinds: [QuestionKind], questionGuidance: String?) async throws -> [Question] {
        recordInput(previousReadingPageTexts, questionKinds, questionGuidance)
        return []
    }

    /// どの答えにも合っていると返す (判定は、この偽物を使う確かめの対象外のため)。
    func judgeWithModel(question: Question, answerText: String) async throws -> Bool {
        true
    }
}

/// フィードバックの動画から問いを作り直す処理 (`replayFeedback`)、フィードバックのディレクトリの読み取り (`loadFeedbackDirectory`)、
/// 作り直した報告の文と書き出し (`feedbackReplayReportText`・`writeFeedbackReplayReport`) を確かめる。
@MainActor struct FeedbackReplayTests {
    /// 見本の録画をフィードバックの動画として渡すと、録画から本文を抽出し直し、その本文から問いを作り直すことを確かめる (偽のモデルの `PageQuotingQuizEngine` は、ページごとに本文を模範の答えにした記述の問いを作る)。
    @Test func 動画から本文を抽出し直して問いを作り直す() async throws {
        let run = try await replayFeedback(
            feedback: makeTestFeedback(pageTexts: ["送られた本文"], pressedQuestionIndex: 0),
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            quizGenerationInput: "pageText",
            quizGenerationModelName: "fake",
            questionPromptCandidate: "original",
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(run.skippedReason == nil)
        #expect(run.questionMakingError == nil)
        #expect(!run.pages.isEmpty)
        // 見本の本の正解の本文のページは、どれも抽出し直した本文のどれかと一致する (送られた本文ではなく、動画から読んだ本文を使っている)。
        // ページをめくる途中の画面も取り込まれるため、抽出し直した本文の側からは比べない。
        // 0.9 は、同じ録画を通しで動かすテスト (`SampleReadingPipelineTests`) の一致の度合いの下限と同じ値 (根拠は同テストの `sampleReadingMatchRateLowerBound`)
        #expect(
            sampleReadingCorrectBodyPageTexts(book: sampleReadingMisakiBook).allSatisfy { correctText in
                run.pages.contains { sampleReadingMatchRate(text: $0.text, correctText: correctText) >= 0.9 }
            },
            "\(run.pages.map(\.text))"
        )
        #expect(!run.pages.contains { $0.text == "送られた本文" })
        #expect(run.questions.map(\.modelAnswer) == run.pages.map(\.text))
        #expect(run.questions.allSatisfy { $0.kind == "written" && $0.answers.isEmpty })
        #expect(run.rejectedQuestions.isEmpty)
    }

    /// フィードバックの前の読書の本文と出題の設定が、問いを作り直す入力に届くことを確かめる。
    @Test func 前の読書の本文と出題の設定が問いを作り直す入力に届く() async throws {
        var inputs: [(previousReadingPageTexts: [String], questionKinds: [QuestionKind], questionGuidance: String?)] = []
        _ = try await replayFeedback(
            feedback: makeTestFeedback(pageTexts: ["送られた本文"], pressedQuestionIndex: 0),
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            quizGenerationInput: "pageText",
            quizGenerationModelName: "fake",
            questionPromptCandidate: "original",
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { _, _ in InputRecordingQuizEngine { inputs.append(($0, $1, $2)) } },
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(inputs.count == 1)
        #expect(inputs.first?.previousReadingPageTexts == ["前の読書の 1 ページ目", "前の読書の 2 ページ目"])
        #expect(inputs.first?.questionKinds == [.written])
        #expect(inputs.first?.questionGuidance == "場面の順序を問う")
    }

    /// 検査で捨てた問い・1 問ごとの失敗・問いを作れなかった時の error が、作り直した結果に入ることを確かめる。
    /// 偽のモデル (`AttemptRecordingQuizEngine`) は、1 ページごとに本文に無い引用の問いを 1 つ捨てられ、1 問は失敗し、作り終えた後に失敗する。
    @Test func 捨てた問いと問いを作れなかった理由が結果に入る() async throws {
        let run = try await replayFeedback(
            feedback: makeTestFeedback(pageTexts: ["送られた本文"], pressedQuestionIndex: 0),
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            quizGenerationInput: "pageText",
            quizGenerationModelName: "fake",
            questionPromptCandidate: "original",
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { _, recordQuestionAttempt in
                AttemptRecordingQuizEngine(recordQuestionAttempt: recordQuestionAttempt, throwsAfterAttempts: true)
            },
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(!run.rejectedQuestions.isEmpty)
        #expect(run.rejectedQuestions.count == run.pages.count)
        #expect(run.rejectedQuestions.allSatisfy { $0.question.evidenceQuote == "本文に無い引用" && $0.rejectionReason == "evidenceQuoteNotInReadingText" })
        #expect(run.questionAttemptErrors.count == run.pages.count)
        #expect(run.questionAttemptErrors.allSatisfy { $0.contains("SecondQuestionError") })
        #expect(run.questionMakingError?.contains("AfterAttemptsError") == true)
        #expect(run.questions.isEmpty)
    }

    /// 本文と問いを、フィードバックと作り直した結果でページの順に並べ、同じか違うか・どちらかに無いページ・前の読書の本文のページの数・押した問い・答え・捨てた問い・1 問ごとの失敗・飛ばした理由を報告の文に出すことを確かめる。
    @Test func 報告の文にフィードバックと作り直した結果を並べる() {
        let reportText = feedbackReplayReportText(
            report: FeedbackReplayReport(
                replayedDateTime: Date(timeIntervalSince1970: 3_000_000),
                commitHash: "abc123",
                feedback: makeTestFeedback(pageTexts: ["1 ページ目", "2 ページ目"], pressedQuestionIndex: 1),
                runs: [
                    makeTestReplayRun(pageTexts: ["1 ページ目", "2 ページ目を読み違えた", "3 ページ目"], skippedReason: nil),
                    makeTestReplayRun(pageTexts: ["1 ページ目"], skippedReason: nil),
                    makeTestReplayRun(pageTexts: [], skippedReason: "モデルが使えない"),
                ]
            )
        )
        #expect(reportText.contains("メモ: 選択肢が本文と合わない"))
        #expect(reportText.contains("出題する問いの種類: written,unknownKind / 問いの作り方の指示: 場面の順序を問う"))
        #expect(reportText.contains("ボタンを押した問い: 2 問目"))
        #expect(reportText.contains("1. [comprehension] 岬で鳴ったものは何か\n   選択肢: 霧笛 / 鐘 / 汽笛 / 太鼓"))
        #expect(reportText.contains("   答え: 鐘 (合っていない)"))
        #expect(reportText.contains("2. [written] ← ボタンを押した問い 主人公は何をしたか"))
        #expect(reportText.contains("1. 同じ: 1 ページ目\n   フィードバック: 1 ページ目"))
        #expect(reportText.contains("2. 違う: 2 ページ目を読み違えた\n   フィードバック: 2 ページ目"))
        #expect(reportText.contains("3. 違う: 3 ページ目\n   フィードバック: (フィードバックに無い)"))
        #expect(reportText.contains("2. 違う: (作り直した本文に無い)\n   フィードバック: 2 ページ目"))
        #expect(reportText.contains("前の読書の本文: 2 ページ"))
        #expect(reportText.contains("モデルが問いを返せなかった: 1 問だけの失敗"))
        #expect(reportText.contains("捨てた問い (evidenceQuoteNotInText): 捨てた問い"))
        #expect(reportText.contains("動かさなかった: モデルが使えない"))
    }

    /// ボタンを問いを選ばずに押したフィードバック (履歴の画面から押した時) は、押した問いに印を付けない。
    @Test func 問いを選ばずに押した時は押した問いの印を付けない() {
        let reportText = feedbackReplayReportText(
            report: FeedbackReplayReport(
                replayedDateTime: Date(timeIntervalSince1970: 3_000_000),
                commitHash: nil,
                feedback: makeTestFeedback(pageTexts: ["1 ページ目"], pressedQuestionIndex: nil),
                runs: []
            )
        )
        #expect(reportText.contains("ボタンを押した問い: 選ばずに押した"))
        #expect(!reportText.contains("← ボタンを押した問い"))
    }

    /// zip を展開した形 (直下に 1 つのディレクトリ) と、直下に JSON を置いた形の両方を読み、動画が無い時は動画の場所を nil にすることを確かめる。
    @Test(arguments: [true, false])
    func フィードバックのディレクトリを読む(hasSubdirectory: Bool) throws {
        let directoryURL = URL.temporaryDirectory.appending(path: "feedback replay tests-\(UUID().uuidString)")
        let feedbackDirectoryURL = hasSubdirectory ? directoryURL.appending(path: "doquiz-feedback-20261213-073500") : directoryURL
        try FileManager.default.createDirectory(at: feedbackDirectoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let feedback = makeTestFeedback(pageTexts: ["1 ページ目"], pressedQuestionIndex: 0)
        try feedbackJSON(feedback: feedback).write(to: feedbackDirectoryURL.appending(path: feedbackJSONFileName))

        let withoutVideo = try loadFeedbackDirectory(directoryURL: directoryURL)
        #expect(withoutVideo.feedback == feedback)
        #expect(withoutVideo.videoURL == nil)

        try Data("動画の代わり".utf8).write(to: feedbackDirectoryURL.appending(path: feedbackVideoFileName))
        #expect(try loadFeedbackDirectory(directoryURL: directoryURL).videoURL?.lastPathComponent == feedbackVideoFileName)
    }

    /// JSON の無いディレクトリは読めない (直下のディレクトリにも無い時)。
    @Test func ディレクトリにJSONが無い時は読めない() throws {
        let directoryURL = URL.temporaryDirectory.appending(path: "feedback replay tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directoryURL.appending(path: "doquiz-feedback-20261213-073500"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        try Data("動画の代わり".utf8).write(to: directoryURL.appending(path: "doquiz-feedback-20261213-073500").appending(path: feedbackVideoFileName))
        #expect(throws: FeedbackReplayError.self) {
            try loadFeedbackDirectory(directoryURL: directoryURL)
        }
    }

    /// JSON が壊れているディレクトリは読めない。
    @Test func ディレクトリのJSONが壊れている時は読めない() throws {
        let directoryURL = URL.temporaryDirectory.appending(path: "feedback replay tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        try Data("{".utf8).write(to: directoryURL.appending(path: feedbackJSONFileName))
        #expect(throws: DecodingError.self) {
            try loadFeedbackDirectory(directoryURL: directoryURL)
        }
    }

    /// 報告を JSON と文の 2 つのファイルに書き、JSON を読み直すと同じ報告になることを確かめる。
    @Test func 報告をJSONと文のファイルに書く() throws {
        let outputDirectoryURL = URL.temporaryDirectory.appending(path: "feedback replay tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outputDirectoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDirectoryURL) }
        let report = FeedbackReplayReport(
            replayedDateTime: Date(timeIntervalSince1970: 3_000_000),
            commitHash: "abc123",
            feedback: makeTestFeedback(pageTexts: ["1 ページ目"], pressedQuestionIndex: 0),
            runs: [makeTestReplayRun(pageTexts: ["1 ページ目"], skippedReason: nil)]
        )
        try writeFeedbackReplayReport(report: report, outputDirectoryURL: outputDirectoryURL)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(FeedbackReplayReport.self, from: Data(contentsOf: outputDirectoryURL.appending(path: "feedback-report.json"))) == report)
        #expect(try String(contentsOf: outputDirectoryURL.appending(path: "feedback-report.txt"), encoding: .utf8) == feedbackReplayReportText(report: report))
    }
}
