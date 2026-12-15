import CoreGraphics
import Foundation
import FoundationModels
import SwiftData
import Testing

@testable import Doquiz

/// 見本の録画を読むために、このテストの bundle を指す class。Swift Testing の struct は `Bundle(for:)` に渡せないため置く。
private final class SampleReadingRecordingBundleToken {}

/// `DoquizTests/SampleReadingRecordings/` に置いた、見本の本の録画のファイルを返す。無い時はテストを落とす。
///
/// 録画は `.github/workflows/sample-reading-recording.yml` が作る。置き方は同 workflow の先頭のコメント。
/// - Parameters:
///   - book: 録画した見本の本
///   - writingDirection: 録画した見本の読書の画面の書き方の向き
func sampleReadingRecordingURL(book: SampleReadingBook, writingDirection: SampleReadingWritingDirection) throws -> URL {
    try #require(
        Bundle(for: SampleReadingRecordingBundleToken.self).url(
            forResource: sampleReadingRecordingFileName(bookID: book.id, writingDirection: writingDirection),
            withExtension: nil
        )
    )
}

/// Vision の文字認識で抽出した本文の、後ろの半分を捨てて返す `PageTextExtractor`。本文の抽出を壊した写しとして、一致の度合いの下限がそれを見つけることを確かめる。
nonisolated struct HalfDroppingPageTextExtractor: PageTextExtractor {
    /// `VisionPageTextExtractor` が抽出した本文の、前の半分の文字だけを返す。
    func extractPageText(image: CGImage) async throws -> String {
        let pageText = try await VisionPageTextExtractor().extractPageText(image: image)
        return String(pageText.prefix(pageText.count / 2))
    }
}

/// 受け取った今回の読書のページごとに、`collectAcceptableQuestions` で記述の問いを 3 問ずつ作ろうとし、
/// 1 問目は本文に無い引用で検査に捨てられ、2 問目は失敗し、3 問目は本文の最初の行を「」で囲んで引用して通る、偽の `QuizEngine`。
/// 問いごとの結果 (`recordQuestionAttempt`) が通しの結果とフィードバックの作り直しの結果 (`FeedbackReplayTests`) に届くことを、モデルを呼ばずに確かめるために使う。
struct AttemptRecordingQuizEngine: QuizEngine {
    /// 端末内のモデルが使えるか。問いの段まで進めるため、使えることにする。
    let availability = SystemLanguageModel.Availability.available
    /// 問い 1 問ごとの結果を受け取る。
    let recordQuestionAttempt: (QuestionAttempt) -> Void

    /// 問いを作り終えた後に `AfterAttemptsError` を投げるか。問いごとの結果を渡した後に問いの段が失敗した時を作るため。
    /// 既定は投げない (ほかのテストは問いの段が成り立つ時を確かめるため)。
    var throwsAfterAttempts = false

    /// 2 問目の失敗を表す error。
    struct SecondQuestionError: Error {}

    /// 問いを作り終えた後の失敗を表す error。
    struct AfterAttemptsError: Error {}

    /// ページごとに 3 問を作ろうとし、検査を通った問いを返す (`throwsAfterAttempts` の時は、作り終えた後に投げる)。前の読書と出題への希望は読まない。
    func makeQuestions(currentReadingPageTexts: [String], previousReadingPageTexts: [String], questionKinds: [QuestionKind], questionGuidance: String?) async throws -> [Question] {
        let questions = try await collectAcceptableQuestions(
            questionPlans: currentReadingPageTexts.flatMap { pageText in
                Array(repeating: (questionKind: QuestionKind.written, currentReadingText: pageText, previousReadingText: ""), count: 3)
            },
            selectedQuestionKinds: questionKinds,
            makeQuestion: { questionPlanIndex, questionPlan in
                switch questionPlanIndex % 3 {
                case 0:
                    return assembleQuestion(questionKind: .written, questionText: "問いは何か。", modelAnswer: "答え", wrongChoices: [], evidenceQuote: "本文に無い引用")
                case 1:
                    throw SecondQuestionError()
                default:
                    return assembleQuestion(
                        questionKind: .written,
                        questionText: "問いは何か。",
                        modelAnswer: "答え",
                        wrongChoices: [],
                        // 括弧で囲んだ引用でも、検査と同じ比べ方で正解の本文に含まれると判定されることを確かめるため、「」で囲む
                        evidenceQuote: "「" + String(questionPlan.currentReadingText.split(separator: "\n").first ?? "") + "」"
                    )
                }
            },
            recordQuestionAttempt: recordQuestionAttempt
        )
        if throwsAfterAttempts {
            throw AfterAttemptsError()
        }
        return questions
    }

    /// どの答えにも合っていると返す (判定は、この偽物を使う確かめの対象外のため)。
    func judgeWithModel(question: Question, answerText: String) async throws -> Bool {
        true
    }
}

/// 正解の本文との一致の度合いの下限。正解のどのページも、録画から足したどれかのページとこの値以上に一致することを求める。
///
/// 0.9 にした理由: CI の xcode-27 の runner で測った値 ( https://github.com/bannzai/doquiz/actions/runs/46388374348 ) は、
/// 正解のページごとの一致の度合いの最も低いものが横書きで 0.944、縦書きで 0.966 だった (差の多くは、ルビを本文とは別の行として読んだ文字。例: 「しおみ」「むてき」)。
/// ルビの行を除くようにした後 (issue https://github.com/bannzai/doquiz/issues/131 ) は、bannzai-mbp-3 の品質チェックで横書き 0.966・縦書き 0.975 だった
/// (CI の runner では測り直していないため、下限は変えていない)。
/// 同じ録画でも Xcode・Vision の版が変わると読み方が変わりうるため、実測の最低から 0.04 ほど下げた。
/// 本文の後ろの半分を捨てる壊した写しは 0.5 前後になり、この下限で見つかる (`本文の抽出を壊すと一致の度合いが下限を下回る`)。
private let sampleReadingMatchRateLowerBound = 0.9

/// 見本の録画から問いまでを通しで動かす `runSampleReadingPipeline` を、Vision の文字認識と偽の問いの生成器で確かめる。
@MainActor struct SampleReadingPipelineTests {
    /// 見本の本の正解の本文。読む順のページごと。
    private let correctPageTexts = sampleReadingCorrectBodyPageTexts(book: sampleReadingMisakiBook)

    /// 横書きと縦書きの録画を通しで動かし、正解のどのページも下限以上に一致するページが取り込まれ (本文でない画面として除かれず)、ページごとに問いが 1 問でき、
    /// 根拠の引用 (抽出した本文の最初の行) が正解の本文に含まれるかが問いごとに返ることを確かめる。
    @Test(arguments: SampleReadingWritingDirection.allCases)
    func 録画から問いまで通しで動き正解と一致する(writingDirection: SampleReadingWritingDirection) async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: writingDirection),
            book: sampleReadingMisakiBook,
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        let report = sampleReadingPipelineReport(result: result)
        // 下限を決めた時の実測値を読めるよう、通った時も結果を出す。
        print("\(writingDirection) の通しの結果\n\(report)")

        #expect(result.correctPageMatchRates.count == correctPageTexts.count)
        #expect(result.correctPageMatchRates.allSatisfy { $0 >= sampleReadingMatchRateLowerBound }, "\(writingDirection) の通しの結果\n\(report)")
        // 本文でないとして除いた画面に、正解のどれかのページと下限以上に一致するもの (誤って除いた本文のページ) が無い
        #expect(
            !result.excludedScreens.contains { excludedScreen in
                excludedScreen.reason == .notBodyText
                    && correctPageTexts.contains { sampleReadingMatchRate(text: excludedScreen.text, correctText: $0) >= sampleReadingMatchRateLowerBound }
            },
            "\(writingDirection) の通しの結果\n\(report)\n除いた画面: \(result.excludedScreens)"
        )
        #expect(result.questionEvidenceChecks.map(\.question.modelAnswer) == result.capturedPageMatches.map(\.capturedPage.text))
        #expect(result.questionEvidenceChecks.contains { $0.evidenceQuoteIsInCorrectText }, "\(writingDirection) の通しの結果\n\(report)")
        // 見本の本のルビ (例: 「霧笛」の「むてき」。2026-12-01 に、横書きの抽出で本文の行の間に 1 行として出ることを観測) は、抽出した本文に行として残らない
        #expect(
            !result.capturedPageMatches.contains { $0.capturedPage.text.split(separator: "\n").contains { ["しおみ", "みさき", "むてき", "ていねい", "ページ"].contains($0) } },
            "\(writingDirection) の通しの結果\n\(report)"
        )
    }

    /// 本文の抽出を壊した写し (後ろの半分を捨てる) を渡すと、正解のどれかのページの一致の度合いが下限を下回ることを確かめる。
    @Test func 本文の抽出を壊すと一致の度合いが下限を下回る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: HalfDroppingPageTextExtractor(),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.correctPageMatchRates.contains { $0 < sampleReadingMatchRateLowerBound }, "\(sampleReadingPipelineReport(result: result))")
    }

    /// どの画面からも空の本文を抽出した時は、ページも問いも 0 件で、正解のどのページの一致の度合いも 0 になることを確かめる。
    @Test func 本文を何も抽出できない時は一致の度合いが0() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: ""),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.capturedPageMatches.isEmpty)
        #expect(result.correctPageMatchRates == Array(repeating: 0, count: correctPageTexts.count))
        #expect(result.questionEvidenceChecks.isEmpty)
    }

    /// どの画面からも目次の本文を抽出した時は、ページを 1 つも足さず、録画の画面を本文でない画面 (`notBodyText`) として、抽出した本文とともに通しの結果に残すことを確かめる。
    @Test func 本文でない画面は除いた画面として通しの結果に残る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: "目次\nはじめに……3"),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.capturedPageMatches.isEmpty)
        #expect(!result.excludedScreens.isEmpty)
        #expect(result.excludedScreens.allSatisfy { $0 == ExcludedCapturedScreen(text: "目次\nはじめに……3", reason: .notBodyText) })
    }

    /// 根拠の引用が正解の本文に (空白と改行を除いて) 含まれる問いには true、含まれない問いには false が返ることを確かめる。
    ///
    /// 文字認識を動かさずに、どの画面からも決まった本文を抽出したことにして確かめる。
    @Test func 根拠の引用が正解の本文に含まれるかが返る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[1]),
            makeQuizEngine: { _, _ in
                FixedQuizEngine(
                    availability: .available,
                    questions: ["霧の濃い日は、灯りだけでは\n船に届かない。", "霧の濃い日は、灯りだけで船に届く。"].map { evidenceQuote in
                        Question(
                            id: UUID(),
                            createdDateTime: .now,
                            kind: .written,
                            text: "三枝は霧の日に何をしたか",
                            choices: [],
                            modelAnswer: "霧笛を鳴らした",
                            evidenceQuote: evidenceQuote,
                            readingSession: nil
                        )
                    },
                    modelJudgement: true
                )
            },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        // どの画面からも同じ本文を抽出したことにしたため、直前のページと同じ本文は足されず、ページは 1 つだけになる。
        // ページを足す処理は抽出した本文の前後の空白を除いて保存するため、段落の頭の全角の空白は残らない。
        #expect(result.capturedPageMatches.map(\.capturedPage.text) == [String(correctPageTexts[1].dropFirst())])
        #expect(result.capturedPageMatches.map(\.closestCorrectPageIndex) == [1])
        #expect(result.capturedPageMatches.map(\.matchRate) == [1])
        #expect(result.questionEvidenceChecks.map(\.evidenceQuoteIsInCorrectText) == [true, false])
    }

    /// 出典のある本 (学問のすゝめ) で、奥付の文を 1 文字読み違えて抽出したページが本文でない画面のページになり、
    /// 奥付の正解の文にある引用と、読み違えた取り込みの文にだけある引用の問いが、どちらも本文でない画面から作った問いになることを確かめる。
    ///
    /// 文字認識を動かさずに、どの画面からも同じ奥付の文を抽出したことにする (録画はページを見分ける入力にだけ使う)。
    @Test func 奥付を取り込んだページと奥付を引用した問いを本文でない画面とする() async throws {
        let book = sampleReadingAozoraBooks[0]
        let source = try #require(book.source)
        // 1 行目は奥付の正解の文のまま、2 行目は「底本」を「底木」と読み違えた文にする
        let capturedColophon = source.colophonLines[0] + "\n" + source.colophonLines[2].replacing("底本", with: "底木")
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: book,
            pageTextExtractor: FixedPageTextExtractor(pageText: capturedColophon),
            makeQuizEngine: { _, _ in
                FixedQuizEngine(
                    availability: .available,
                    questions: [source.colophonLines[0], source.colophonLines[2].replacing("底本", with: "底木")].map { evidenceQuote in
                        Question(
                            id: UUID(),
                            createdDateTime: .now,
                            kind: .written,
                            text: "この本の底本は何か",
                            choices: [],
                            modelAnswer: "日本の名著",
                            evidenceQuote: evidenceQuote,
                            readingSession: nil
                        )
                    },
                    modelJudgement: true
                )
            },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.capturedPageMatches.map(\.isNonBodyScreen) == [true])
        #expect(result.questionEvidenceChecks.map(\.evidenceQuoteIsInCorrectText) == [false, false])
        #expect(result.questionEvidenceChecks.map(\.evidenceQuoteIsOnlyInNonBodyText) == [true, true])
    }

    /// 問いを作る生成器に、録画から足したページの画像が、足したページと同じ数だけ取り込んだ順に渡ることを確かめる (画像の入力で問いを作るため)。
    ///
    /// 画像の順は、渡された画像を本文の抽出に通し直した本文が、足したページの本文と同じ並びになるかで確かめる。
    @Test func 問いを作る生成器に足したページの画像が同じ数と順で渡る() async throws {
        var receivedPageImages: [CGImage] = []
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { capturedPageImages, _ in
                receivedPageImages = capturedPageImages
                return PageQuotingQuizEngine()
            },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(!result.capturedPageMatches.isEmpty)
        var receivedPageImageTexts: [String] = []
        for receivedPageImage in receivedPageImages {
            receivedPageImageTexts.append(
                try await VisionPageTextExtractor().extractPageText(image: receivedPageImage).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        #expect(receivedPageImageTexts == result.capturedPageMatches.map(\.capturedPage.text))
    }

    /// 生成器が渡した問いごとの結果のうち、検査で捨てた問いは理由と正解の本文に含まれるかを付けて、失敗は error のまま、通しの結果に届くことを確かめる。
    ///
    /// 文字認識を動かさずに、どの画面からも決まった本文を抽出したことにして、ページを 1 つにする。
    @Test func 問いごとの結果が通しの結果に届く() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[1]),
            makeQuizEngine: { _, recordQuestionAttempt in AttemptRecordingQuizEngine(recordQuestionAttempt: recordQuestionAttempt) },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.questionMakingError == nil)
        #expect(result.questionEvidenceChecks.map(\.evidenceQuoteIsInCorrectText) == [true])
        #expect(result.rejectedQuestionChecks.map(\.question.evidenceQuote) == ["本文に無い引用"])
        #expect(result.rejectedQuestionChecks.map(\.rejectionReason) == [.evidenceQuoteNotInReadingText])
        #expect(result.rejectedQuestionChecks.map(\.evidenceQuoteIsInCorrectText) == [false])
        #expect(result.questionAttemptErrors.count == 1)
        #expect(result.questionAttemptErrors.first is AttemptRecordingQuizEngine.SecondQuestionError)
        // ページは 1 つで、通った問いと捨てた問いが 1 問ずつ
        #expect(result.returnedQuestionCount == 2)
    }

    /// 問いごとの結果を渡した後に問いの段が失敗しても、それまでにモデルが返した問い (通った問いを含む) の数が結果に残ることを確かめる。
    @Test func 問いの段が後から失敗してもモデルが返した問いの数が残る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[1]),
            makeQuizEngine: { _, recordQuestionAttempt in
                AttemptRecordingQuizEngine(recordQuestionAttempt: recordQuestionAttempt, throwsAfterAttempts: true)
            },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.questionMakingError is AttemptRecordingQuizEngine.AfterAttemptsError)
        #expect(result.questionEvidenceChecks.isEmpty)
        #expect(result.returnedQuestionCount == 2)
    }

    /// 問いごとの結果を渡さない生成器 (偽の生成器) では、モデルが返した問いの数は作った問いの数になることを確かめる。
    @Test func 問いごとの結果を渡さない生成器では作った問いの数を数える() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[1]),
            makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.questionEvidenceChecks.count == 1)
        #expect(result.returnedQuestionCount == 1)
    }

    /// 問いを作る段が失敗した時は、投げずに、足したページと一致の度合いを残したまま、問いを空にして失敗を結果に入れることを確かめる。
    @Test func 問いを作れない時も抽出した本文を残して失敗を返す() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(book: sampleReadingMisakiBook, writingDirection: .horizontal),
            book: sampleReadingMisakiBook,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[0]),
            makeQuizEngine: { _, _ in
                FixedQuizEngine(availability: .unavailable(.modelNotReady), questions: [], modelJudgement: true)
            },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.capturedPageMatches.map(\.closestCorrectPageIndex) == [0])
        #expect(result.questionEvidenceChecks.isEmpty)
        #expect(result.questionMakingError is QuizModelUnavailableError)
    }
}

/// 通しの結果を、録画から足したページごとの本文と一致の度合い、正解のページごとの一致の度合い、問いごとの根拠の引用の検査の結果を並べた文にして返す。
/// テストの結果を人が読むためのもの。
private func sampleReadingPipelineReport(result: SampleReadingPipelineResult) -> String {
    (result.capturedPageMatches.enumerated().map { index, capturedPageMatch in
        "録画から足したページ \(index + 1): 最も近い正解は \(capturedPageMatch.closestCorrectPageIndex + 1) ページ目 一致の度合い \(capturedPageMatch.matchRate)\n\(capturedPageMatch.capturedPage.text)"
    }
        + result.correctPageMatchRates.enumerated().map { index, matchRate in "正解の \(index + 1) ページ目の一致の度合い: \(matchRate)" }
        + result.questionEvidenceChecks.map { "根拠の引用が正解に含まれるか \($0.evidenceQuoteIsInCorrectText): \($0.question.evidenceQuote)" })
        .joined(separator: "\n")
}
