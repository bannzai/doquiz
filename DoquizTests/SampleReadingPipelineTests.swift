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

/// 受け取った今回の読書のページごとに、そのページの本文の最初の行を根拠の引用にした記述の問いを 1 問ずつ作る、偽の `QuizEngine`。
///
/// 入力を読まない `FixedQuizEngine` では、問いの段が抽出した本文を受け取ったかを確かめられないため、受け取った本文から問いを作る。
/// 本物のモデルでの問いの作成は、別の issue (品質チェックの macOS アプリ。 https://github.com/bannzai/doquiz/issues/114 ) で確かめる。
private struct PageQuotingQuizEngine: QuizEngine {
    /// 端末内のモデルが使えるか。問いの段まで進めるため、使えることにする。
    let availability = SystemLanguageModel.Availability.available

    /// `currentReadingPageTexts` のページごとに、本文の最初の行を根拠の引用にした問いを返す。ほかの引数は読まない。
    func makeQuestions(currentReadingPageTexts: [String], previousReadingPageTexts: [String], questionKinds: [QuestionKind], questionGuidance: String?) async throws -> [Question] {
        currentReadingPageTexts.map { pageText in
            Question(
                id: UUID(),
                createdDateTime: .now,
                kind: .written,
                text: "この場面で起きたことを書いてください",
                choices: [],
                modelAnswer: pageText,
                evidenceQuote: String(pageText.split(separator: "\n").first ?? ""),
                readingSession: nil
            )
        }
    }

    /// どの答えにも合っていると返す (判定はこのテストの対象外)。
    func judgeWithModel(question: Question, answerText: String) async throws -> Bool {
        true
    }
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
            quizEngine: PageQuotingQuizEngine(),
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
            quizEngine: PageQuotingQuizEngine(),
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
            quizEngine: PageQuotingQuizEngine(),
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
            quizEngine: FixedQuizEngine(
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
            ),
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
