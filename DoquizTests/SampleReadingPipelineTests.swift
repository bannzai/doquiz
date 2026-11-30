import CoreGraphics
import Foundation
import FoundationModels
import SwiftData
import Testing

@testable import Doquiz

/// 見本の録画を読むために、このテストの bundle を指す class。Swift Testing の struct は `Bundle(for:)` に渡せないため置く。
private final class SampleReadingRecordingBundleToken {}

/// `DoquizTests/SampleReadingRecordings/` に置いた見本の録画のファイルを返す。
///
/// 録画は `.github/workflows/sample-reading-recording.yml` が作る。置き方は同 workflow の先頭のコメント。
/// - Parameter writingDirection: 録画した見本の読書の画面の書き方の向き
func sampleReadingRecordingURL(writingDirection: SampleReadingWritingDirection) throws -> URL {
    try #require(Bundle(for: SampleReadingRecordingBundleToken.self).url(forResource: "sample-reading-\(writingDirection.rawValue)", withExtension: "mp4"))
}

/// Vision の文字認識で抽出した本文の、後ろの半分を捨てて返す `PageTextExtractor`。本文の抽出を壊した写しとして、一致の度合いの下限がそれを見つけることを確かめる。
nonisolated private struct HalfDroppingPageTextExtractor: PageTextExtractor {
    /// `VisionPageTextExtractor` が抽出した本文の、前の半分の文字だけを返す。
    func extractPageText(image: CGImage) async throws -> String {
        let pageText = try await VisionPageTextExtractor().extractPageText(image: image)
        return String(pageText.prefix(pageText.count / 2))
    }
}

/// 正解の本文との一致の度合いの下限。正解のどのページも、録画から足したどれかのページとこの値以上に一致することを求める。
///
/// 0.9 にした理由: CI の xcode-27 の runner で測った値 ( https://github.com/bannzai/doquiz/actions/runs/46388374348 ) は、
/// 正解のページごとの一致の度合いの最も低いものが横書きで 0.944、縦書きで 0.966 だった (差の多くは、ルビを本文とは別の行として読んだ文字。例: 「しおみ」「むてき」)。
/// 同じ録画でも Xcode・Vision の版が変わると読み方が変わりうるため、実測の最低から 0.04 ほど下げた。
/// 本文の後ろの半分を捨てる壊した写しは 0.5 前後になり、この下限で見つかる (`本文の抽出を壊すと一致の度合いが下限を下回る`)。
private let sampleReadingMatchRateLowerBound = 0.9

/// 見本の録画から問いまでを通しで動かす `runSampleReadingPipeline` を、Vision の文字認識と偽の問いの生成器で確かめる。
@MainActor struct SampleReadingPipelineTests {
    /// 見本の本の正解の本文。読む順のページごと。
    private let correctPageTexts = sampleReadingPageMarkups.map { sampleReadingCorrectPageText(pageMarkup: $0) }

    /// 横書きと縦書きの録画を通しで動かし、正解のどのページも下限以上に一致するページが取り込まれ、ページごとに問いが 1 問でき、
    /// 根拠の引用 (抽出した本文の最初の行) が正解の本文に含まれるかが問いごとに返ることを確かめる。
    @Test(arguments: SampleReadingWritingDirection.allCases)
    func 録画から問いまで通しで動き正解と一致する(writingDirection: SampleReadingWritingDirection) async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: writingDirection),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        let report = sampleReadingPipelineReport(result: result)
        // 下限を決めた時の実測値を読めるよう、通った時も結果を出す。
        print("\(writingDirection) の通しの結果\n\(report)")

        #expect(result.correctPageMatchRates.count == correctPageTexts.count)
        #expect(result.correctPageMatchRates.allSatisfy { $0 >= sampleReadingMatchRateLowerBound }, "\(writingDirection) の通しの結果\n\(report)")
        #expect(result.questionEvidenceChecks.map(\.question.modelAnswer) == result.capturedPageMatches.map(\.capturedPage.text))
        #expect(result.questionEvidenceChecks.contains { $0.evidenceQuoteIsInCorrectText }, "\(writingDirection) の通しの結果\n\(report)")
    }

    /// 本文の抽出を壊した写し (後ろの半分を捨てる) を渡すと、正解のどれかのページの一致の度合いが下限を下回ることを確かめる。
    @Test func 本文の抽出を壊すと一致の度合いが下限を下回る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: .horizontal),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: HalfDroppingPageTextExtractor(),
            makeQuizEngine: { _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.correctPageMatchRates.contains { $0 < sampleReadingMatchRateLowerBound }, "\(sampleReadingPipelineReport(result: result))")
    }

    /// どの画面からも空の本文を抽出した時は、ページも問いも 0 件で、正解のどのページの一致の度合いも 0 になることを確かめる。
    @Test func 本文を何も抽出できない時は一致の度合いが0() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: .horizontal),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: FixedPageTextExtractor(pageText: ""),
            makeQuizEngine: { _ in PageQuotingQuizEngine() },
            questionKinds: [.written],
            modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        )
        #expect(result.capturedPageMatches.isEmpty)
        #expect(result.correctPageMatchRates == Array(repeating: 0, count: correctPageTexts.count))
        #expect(result.questionEvidenceChecks.isEmpty)
    }

    /// 根拠の引用が正解の本文に (空白と改行を除いて) 含まれる問いには true、含まれない問いには false が返ることを確かめる。
    ///
    /// 文字認識を動かさずに、どの画面からも決まった本文を抽出したことにして確かめる。
    @Test func 根拠の引用が正解の本文に含まれるかが返る() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: .horizontal),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[1]),
            makeQuizEngine: { _ in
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

    /// 問いを作る生成器に、録画から足したページの画像が、足したページと同じ数だけ取り込んだ順に渡ることを確かめる (画像の入力で問いを作るため)。
    ///
    /// 画像の順は、渡された画像を本文の抽出に通し直した本文が、足したページの本文と同じ並びになるかで確かめる。
    @Test func 問いを作る生成器に足したページの画像が同じ数と順で渡る() async throws {
        var receivedPageImages: [CGImage] = []
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: .horizontal),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: VisionPageTextExtractor(),
            makeQuizEngine: { capturedPageImages in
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

    /// 問いを作る段が失敗した時は、投げずに、足したページと一致の度合いを残したまま、問いを空にして失敗を結果に入れることを確かめる。
    @Test func 問いを作れない時も抽出した本文を残して失敗を返す() async throws {
        let result = try await runSampleReadingPipeline(
            videoURL: try sampleReadingRecordingURL(writingDirection: .horizontal),
            correctPageTexts: correctPageTexts,
            pageTextExtractor: FixedPageTextExtractor(pageText: correctPageTexts[0]),
            makeQuizEngine: { _ in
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
