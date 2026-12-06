import Foundation
import Testing

@testable import Doquiz

/// 画面から抽出した文 `screenText` が、`book` の 1 ページ目 (`sampleReadingPages` の先頭) を写した画面の文かを返す。
///
/// 1 ページ目の正解の文の 2 字の並びが下限 (`sampleReadingBigramCoverageLowerBound`) 以上重なり、2 ページ目の正解の文より多く重なる時に true。
/// 2 ページ目と比べるのは、青空文庫の本の 1 ページ目が表紙 (本の名前と著者だけの短い文) で、短い文は 1 字の読み違いで割合が大きく下がる一方、
/// 頭が欠けた録画の最初の画面 (2 ページ目) との違いは、どちらのページの文に多く重なるかで見分けられるため。
func isSampleReadingFirstPageScreen(screenText: String, book: SampleReadingBook) -> Bool {
    let pages = sampleReadingPages(book: book)
    let screenBigrams = sampleReadingBigrams(text: screenText)
    let firstPageCoverage = sampleReadingBigramCoverage(text: sampleReadingCorrectPageText(pageMarkup: pages[0].markup), otherBigrams: screenBigrams)
    return firstPageCoverage >= sampleReadingBigramCoverageLowerBound
        && firstPageCoverage > sampleReadingBigramCoverage(text: sampleReadingCorrectPageText(pageMarkup: pages[1].markup), otherBigrams: screenBigrams)
}

/// 見本の本の録画 (`DoquizTests/SampleReadingRecordings/` の `sample-reading-<本>-<向き>.mp4`) が、1 ページ目から始まっていることを確かめる。
///
/// 録画の workflow が画面を開いた合図のログを見てから録画が始まるまでの遅れ (0.6〜10.2 秒。run 47541867721) が、UI テストが 1 ページ目で止まる秒数を超えると、
/// 録画は 2 ページ目から始まり、その録画を使うテストと品質チェックが、1 ページ目の欠けを本文の抽出の誤りとして数える (issue #173)。
@MainActor struct SampleReadingRecordingFirstPageTests {
    /// どの見本の本の録画も、最初に取り出した画面が 1 ページ目を写している。
    @Test(arguments: sampleReadingRecordings.map { ($0.book.id, $0.writingDirection) })
    func 録画の最初の画面が1ページ目(bookID: String, writingDirection: SampleReadingWritingDirection) async throws {
        let book = try #require(sampleReadingBooks.first { $0.id == bookID })
        var images = try await VideoScreenCapture(
            videoURL: try sampleReadingRecordingURL(book: book, writingDirection: writingDirection), frameInterval: readingPauseAfterEachImage
        )
        .start()
        .makeAsyncIterator()
        // 先に取り出してから #require に渡す (#require の中で await を使わないため)
        let firstImage = try await images.next()
        let firstText = try await VisionPageTextExtractor().extractPageText(image: try #require(firstImage))
        #expect(
            isSampleReadingFirstPageScreen(screenText: firstText, book: book),
            "\(sampleReadingRecordingFileName(bookID: bookID, writingDirection: writingDirection)) の最初の画面: \(firstText)"
        )
    }

    /// どの見本の本でも、1 ページ目の正解の文は 1 ページ目の画面とみなし、2 ページ目の正解の文 (頭が欠けた録画の最初の画面) はみなさない
    /// (判定が、頭の欠けた録画を見つけられることの確認)。
    @Test(arguments: sampleReadingBooks.map(\.id))
    func 二ページ目の画面は一ページ目とみなさない(bookID: String) throws {
        let book = try #require(sampleReadingBooks.first { $0.id == bookID })
        let pages = sampleReadingPages(book: book)
        #expect(isSampleReadingFirstPageScreen(screenText: sampleReadingCorrectPageText(pageMarkup: pages[0].markup), book: book))
        #expect(!isSampleReadingFirstPageScreen(screenText: sampleReadingCorrectPageText(pageMarkup: pages[1].markup), book: book))
    }
}
