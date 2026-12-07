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
    ///
    /// 録画の一覧を `@Test(arguments:)` に渡さず中で回すのは、一覧が main actor の定数で、引数は main actor の外で読まれるため。
    @Test func 録画の最初の画面が1ページ目() async throws {
        for (book, writingDirection) in sampleReadingRecordings {
            let fileName = sampleReadingRecordingFileName(bookID: book.id, writingDirection: writingDirection)
            var images = try await VideoScreenCapture(
                videoURL: try sampleReadingRecordingURL(book: book, writingDirection: writingDirection), frameInterval: readingPauseAfterEachImage
            )
            .start()
            .makeAsyncIterator()
            // 先に取り出してから #require に渡す (#require の中で await を使わないため)
            let firstImage = try await images.next()
            let firstText = try await VisionPageTextExtractor().extractPageText(image: try #require(firstImage, "\(fileName) から画面を取り出せなかった"))
            #expect(isSampleReadingFirstPageScreen(screenText: firstText, book: book), "\(fileName) の最初の画面: \(firstText)")
        }
    }

    /// どの見本の本でも、1 ページ目の正解の文は 1 ページ目の画面とみなし、2 ページ目の正解の文 (頭が欠けた録画の最初の画面) はみなさない
    /// (判定が、頭の欠けた録画を見つけられることの確認)。
    @Test func 二ページ目の画面は一ページ目とみなさない() {
        for book in sampleReadingBooks {
            let pages = sampleReadingPages(book: book)
            #expect(isSampleReadingFirstPageScreen(screenText: sampleReadingCorrectPageText(pageMarkup: pages[0].markup), book: book), "\(book.id)")
            #expect(!isSampleReadingFirstPageScreen(screenText: sampleReadingCorrectPageText(pageMarkup: pages[1].markup), book: book), "\(book.id)")
        }
    }

    /// 1 ページ目にも 2 ページ目にも下限以上重なる画面 (めくりの途中で 2 つのページが写った画面) は、2 ページ目より多く重ならないため 1 ページ目とみなさない。
    @Test func 二つのページが写った画面は一ページ目とみなさない() {
        for book in sampleReadingBooks {
            let pages = sampleReadingPages(book: book)
            #expect(
                !isSampleReadingFirstPageScreen(
                    screenText: sampleReadingCorrectPageText(pageMarkup: pages[0].markup) + sampleReadingCorrectPageText(pageMarkup: pages[1].markup),
                    book: book
                ),
                "\(book.id)"
            )
        }
    }

    /// 2 ページ目より多く重なっても下限に届かない画面 (1 ページ目の文の初めの一部だけを読んだ画面) は、1 ページ目とみなさない。
    ///
    /// 本文の長い見本の本 (`sampleReadingMisakiBook`) で確かめる。表紙だけの 1 ページ目は短く、一部を切り出すと 2 字の並びが残らないため。
    @Test func 一ページ目の一部だけの画面は一ページ目とみなさない() throws {
        let pages = sampleReadingPages(book: sampleReadingMisakiBook)
        let firstPageText = sampleReadingCorrectPageText(pageMarkup: pages[0].markup)
        // 初めの 3 分の 1 は、重なりが下限 (`sampleReadingBigramCoverageLowerBound`) に届かず、2 ページ目の文とはほとんど重ならない長さ
        let screenText = String(firstPageText.prefix(firstPageText.count / 3))
        let screenBigrams = sampleReadingBigrams(text: screenText)
        let firstPageCoverage = sampleReadingBigramCoverage(text: firstPageText, otherBigrams: screenBigrams)
        // 入力が「下限に届かないが 2 ページ目より多く重なる」に当たることを先に確かめる (当たらなければこのテストは片方の条件を確かめていない)
        try #require(firstPageCoverage < sampleReadingBigramCoverageLowerBound)
        try #require(firstPageCoverage > sampleReadingBigramCoverage(text: sampleReadingCorrectPageText(pageMarkup: pages[1].markup), otherBigrams: screenBigrams))
        #expect(!isSampleReadingFirstPageScreen(screenText: screenText, book: sampleReadingMisakiBook))
    }
}
