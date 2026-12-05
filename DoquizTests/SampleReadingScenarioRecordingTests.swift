import Foundation
import SwiftData
import Testing

@testable import Doquiz

/// 録画のファイルを読むために、このテストの bundle を指す class。Swift Testing の struct は `Bundle(for:)` に渡せないため置く。
private final class SampleReadingScenarioRecordingBundleToken {}

/// `DoquizTests/SampleReadingRecordings/` に置いた、台本 `recording` の録画のファイルを返す。
///
/// 録画は `.github/workflows/sample-reading-recording.yml` が作る。ファイルの名前は同 workflow が合図のログの台本の名前から作る。
func sampleReadingScenarioRecordingURL(recording: SampleReadingScenarioRecording) throws -> URL {
    try #require(
        Bundle(for: SampleReadingScenarioRecordingBundleToken.self).url(forResource: "sample-reading-\(recording.recordingName)", withExtension: "mp4"),
        "\(recording.recordingName) の録画が無い"
    )
}

/// 台本 `recording` の録画を、本文の抽出 `pageTextExtractor` で、録画から問いまでを通しで動かす処理 (`runSampleReadingPipeline`) に流し、正解と比べた結果を返す。
/// 問いは、取り込んだページの最初の行を引用する偽の生成器で作る (問いの段はこのテストで確かめない)。
@MainActor
func sampleReadingScenarioRecordingComparison(
    recording: SampleReadingScenarioRecording, pageTextExtractor: any PageTextExtractor
) async throws -> SampleReadingScenarioComparison {
    let result = try await runSampleReadingPipeline(
        videoURL: try sampleReadingScenarioRecordingURL(recording: recording),
        book: sampleReadingPipelineBook(book: recording.book),
        pageTextExtractor: pageTextExtractor,
        makeQuizEngine: { _, _ in PageQuotingQuizEngine() },
        questionKinds: [.written],
        modelContext: ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
    )
    return sampleReadingScenarioComparison(
        recording: recording,
        capturedPageTexts: result.capturedPageMatches.map(\.capturedPage.text),
        excludedScreens: result.excludedScreens
    )
}

/// 読書アプリを模倣した見た目の台本の録画を、Vision の文字認識で通しで動かし、正解と比べる。
///
/// 合わない所の一覧はテストの出力に書く (直すことは issue #166 の範囲外で、一覧を直す issue の材料にするため)。
/// テストが落ちるのは、録画と正解の対応が崩れた時 (録画が無い・本文がほとんど取り込まれない) と、比べ方が抽出の誤りを見つけられない時。
@MainActor struct SampleReadingScenarioRecordingTests {
    /// どの台本の録画も、通しで動かすと、比べた本文のブロックのうち下限以上が取り込んだページに残る。合わない所の一覧は、通った時も出力に書く。
    @Test(arguments: sampleReadingScenarioRecordings)
    func 台本の録画を通しで動かし正解と比べる(recording: SampleReadingScenarioRecording) async throws {
        let comparison = try await sampleReadingScenarioRecordingComparison(recording: recording, pageTextExtractor: VisionPageTextExtractor())
        print(
            "===== 台本の録画と正解の比べ (\(recording.displayName)) 残った割合 \(comparison.bodyBlockRecall)\n"
                + sampleReadingScenarioReport(title: recording.recordingName, comparison: comparison)
        )
        #expect(comparison.comparedBodyBlockCount > 0)
        #expect(comparison.bodyBlockRecall >= sampleReadingScenarioRecallLowerBound(behavior: recording.behavior), "\(recording.recordingName)")
    }

    /// 本文の抽出を壊す (後ろの半分を捨てる) と、1 ページずつ読む台本の録画でも残った割合が下限を下回る (比べ方が抽出の誤りを見つけられることの確認)。
    @Test func 本文の抽出を壊すと残った割合が下限を下回る() async throws {
        let recording = try #require(sampleReadingScenarioRecordings.first { $0.behavior == .steadyRead })
        let comparison = try await sampleReadingScenarioRecordingComparison(recording: recording, pageTextExtractor: HalfDroppingPageTextExtractor())
        #expect(
            comparison.bodyBlockRecall < sampleReadingScenarioRecallLowerBound(behavior: recording.behavior),
            "\(sampleReadingScenarioReport(title: recording.recordingName, comparison: comparison))"
        )
    }
}

/// 読み方 `behavior` の台本の録画で、比べた本文のブロックのうち取り込んだページに残る割合の下限。
///
/// 値は、CI の run 47548939947 で 19 本の録画を流した実測の、読み方ごとの最小値から 0.1 ほど下げた値
/// (同じ録画を流しても runner によって文字認識が少し揺れることを見込むため。最小値: 読書の前後 0.875・速くめくる 0.692・1 ページずつ 0.913・
/// 進んで戻る 1.0・メニューや通知 0.957・めくりかけ 0.875・別のアプリに移る 0.696・速く払う 1.0)。
/// 実測が下限より下がった時は、録画か本文の抽出のどちらかが変わったため、合わない所の一覧を読んで原因を確かめる。
func sampleReadingScenarioRecallLowerBound(behavior: SampleReadingScenarioBehavior) -> Double {
    switch behavior {
    case .journey, .halfTurn:
        0.75
    case .rapidFlip, .appSwitch:
        0.6
    case .steadyRead:
        0.8
    case .overlays:
        0.85
    case .backAndForth, .scrollFlick:
        0.9
    }
}
