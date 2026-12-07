import CryptoKit
import Foundation
import SwiftData
import Testing

@testable import Doquiz

/// 録画のファイルを読むために、このテストの bundle を指す class。Swift Testing の struct は `Bundle(for:)` に渡せないため置く。
private final class SampleReadingScenarioRecordingBundleToken {}

/// `DoquizTests/SampleReadingRecordings/` に置いた、台本 `recording` の録画のファイルを返す。無い時はテストを落とす。
///
/// 録画は `.github/workflows/sample-reading-recording.yml` が作り、GitHub の Release に上げる。リポジトリには入れず、テストの前に
/// `scripts/fetch-sample-reading-scenario-recordings.sh` が録画の一覧 (`SampleReadingScenarioRecordingManifest`) のとおりに取り出して置く。
/// ファイルの名前は同 workflow が合図のログの台本の名前から作る。
func sampleReadingScenarioRecordingURL(recording: SampleReadingScenarioRecording) throws -> URL {
    try #require(
        Bundle(for: SampleReadingScenarioRecordingBundleToken.self).url(forResource: "sample-reading-\(recording.recordingName)", withExtension: "mp4"),
        "\(recording.recordingName) の録画が無い"
    )
}

/// 台本の録画の一覧 (`DoquizTests/SampleReadingRecordings/sample-reading-scenario-recordings.json`)。録画ごとの取得元 (Release のタグとファイル名) と中身のハッシュ。
/// 形は `scripts/fetch-sample-reading-scenario-recordings.sh` のヘッダーが決める。
struct SampleReadingScenarioRecordingManifest: Decodable {
    /// 録画 1 本の取得元とハッシュ。
    struct Entry: Decodable {
        /// ファイルの名前。
        let name: String
        /// 録画を置いた Release のタグ。
        let tag: String
        /// 中身の SHA-256 (小文字の 16 進)。
        let sha256: String
    }

    /// 録画の取得元とハッシュ。
    let recordings: [Entry]
}

/// テストの bundle に入った台本の録画の一覧を読んで返す。無い時と読めない時はテストを落とす。
func sampleReadingScenarioRecordingManifest() throws -> SampleReadingScenarioRecordingManifest {
    try JSONDecoder().decode(
        SampleReadingScenarioRecordingManifest.self,
        from: Data(
            contentsOf: try #require(
                Bundle(for: SampleReadingScenarioRecordingBundleToken.self).url(forResource: "sample-reading-scenario-recordings", withExtension: "json"),
                "台本の録画の一覧が無い"
            )
        )
    )
}

/// 台本 `recording` の録画の最初の場面に必ず出る文。録画の頭が欠けていないか (最初に取り出した画面がこの文を含むか) を確かめるために使う。
func sampleReadingScenarioFirstSceneText(recording: SampleReadingScenarioRecording) -> String {
    switch recording.steps.first?.scene {
    case .doquizBook:
        sampleReadingDoquizBookLines[1]
    case .library:
        sampleReadingLibraryHeaderLines[0]
    default:
        // 本文の最初のページを開く場面 (めくる形の 1 ページ目・スクロールの先頭) は、本文の最初の 2 つのブロック (章の見出しと最初の段落) を出す。
        // 見出しだけで比べると、短い見出しの 1 字の読み違い (「第5章」を「男5草」。CI の run 47664658011) で、頭が欠けていない録画を欠けたと判定した
        sampleReadingAppBodyBlocks(book: recording.book).prefix(2).map(\.text).joined(separator: "\n")
    }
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

    /// 録画の一覧に、どの台本の録画も 1 回ずつあり、一覧に無い台本も、台本に無い録画も無い。
    @Test func 録画の一覧は台本の録画と一対一() throws {
        let names = try sampleReadingScenarioRecordingManifest().recordings.map(\.name)
        #expect(names.sorted() == sampleReadingScenarioRecordings.map { "sample-reading-\($0.recordingName).mp4" }.sorted())
        #expect(Set(names).count == names.count)
    }

    /// bundle に入った録画の中身のハッシュが、録画の一覧のハッシュと同じ (取り出しを飛ばした・古い録画が残った時に、黙って通らないため)。
    @Test(arguments: sampleReadingScenarioRecordings)
    func 録画の中身のハッシュが一覧と同じ(recording: SampleReadingScenarioRecording) throws {
        #expect(
            SHA256.hash(data: try Data(contentsOf: try sampleReadingScenarioRecordingURL(recording: recording))).map { String(format: "%02x", $0) }.joined()
                == (try #require(try sampleReadingScenarioRecordingManifest().recordings.first { $0.name == "sample-reading-\(recording.recordingName).mp4" })).sha256
        )
    }

    /// どの台本の録画も、最初に取り出した画面に、台本の最初の場面の文が出ている (録画が台本の途中から始まって、頭が欠けていない)。
    /// run 47541867721 の録画は、合図から録画が始まるまでの遅れで 2 本の頭が欠け、本文が残らなかった所を 11 件多く数えた。
    @Test(arguments: sampleReadingScenarioRecordings)
    func 録画の頭が欠けていない(recording: SampleReadingScenarioRecording) async throws {
        var images = try await VideoScreenCapture(
            videoURL: try sampleReadingScenarioRecordingURL(recording: recording), frameInterval: readingPauseAfterEachImage
        )
        .start()
        .makeAsyncIterator()
        // 先に取り出してから #require に渡す (#require の中で await を使わないため)
        let firstImage = try await images.next()
        let firstText = try await VisionPageTextExtractor().extractPageText(image: try #require(firstImage))
        #expect(
            sampleReadingBigramCoverage(text: sampleReadingScenarioFirstSceneText(recording: recording), otherBigrams: sampleReadingBigrams(text: firstText))
                >= sampleReadingBigramCoverageLowerBound,
            "\(recording.recordingName) の最初の画面: \(firstText)"
        )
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
/// 値は、録画の頭の欠けを直した 25 本を CI で流した実測 (run 47668371061) の、読み方ごとの最小値から 0.1 ほど下げた値
/// (同じ録画を流しても runner によって文字認識が少し揺れることを見込むため。最小値: 読書の前後 0.84・1 ページずつ 0.84・1 秒強でめくる 0.88・
/// メニューや通知 0.96・めくりかけ 0.96・速くめくる 1.0・進んで戻る 1.0・別のアプリに移る 1.0・速く払う 1.0)。
/// 約 10 分かけて長く読む読み方は、この読み方を足した 26 本を流した実測 (run 47859223402) の 0.94 から同じく 0.1 ほど下げた。
/// 実測が下限より下がった時は、録画か本文の抽出のどちらかが変わったため、合わない所の一覧を読んで原因を確かめる。
func sampleReadingScenarioRecallLowerBound(behavior: SampleReadingScenarioBehavior) -> Double {
    switch behavior {
    case .journey, .steadyRead:
        0.7
    case .moderateFlip:
        0.75
    case .overlays, .halfTurn, .longRead:
        0.85
    case .rapidFlip, .backAndForth, .appSwitch, .scrollFlick:
        0.9
    }
}
