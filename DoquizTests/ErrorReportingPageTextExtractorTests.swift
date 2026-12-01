import CoreGraphics
import Foundation
import Testing
import os

@testable import Doquiz

/// 決まった error を投げる `PageTextExtractor`。抽出の失敗を起こすために使う。
nonisolated private struct FailingPageTextExtractor: PageTextExtractor {
    /// 投げる error。
    let error: TestExtractionError

    /// 画像を読まずに `error` を投げる。
    func extractPageText(image: CGImage) async throws -> String {
        throw error
    }
}

/// テストで投げる、見分けの付く error。
nonisolated private struct TestExtractionError: Error, Equatable, CustomStringConvertible {
    /// error の説明。失敗の説明の文に入る。
    let description: String
}

/// `ErrorReportingPageTextExtractor` が、抽出の成否を変えずに、失敗の時だけ説明を書くことを確かめる。
struct ErrorReportingPageTextExtractorTests {
    /// 渡す画像。中身は包む抽出が読まないため、何でもよい。
    private let image = renderTextImage(text: "本文", isVertical: false, fontSize: 40, originInImage: .zero, frameSize: textImageSize)

    /// 抽出に成功した時は、包んだ抽出の本文をそのまま返し、説明を書かないことを確かめる。
    @Test func 成功した時は本文をそのまま返し何も書かない() async throws {
        let writtenTexts = OSAllocatedUnfairLock<[String]>(initialState: [])
        #expect(
            try await ErrorReportingPageTextExtractor(
                pageTextExtractor: FixedPageTextExtractor(pageText: "一行目\n二行目"),
                writeFailure: { text in writtenTexts.withLock { $0.append(text) } }
            )
            .extractPageText(image: image)
                == "一行目\n二行目"
        )
        #expect(writtenTexts.withLock { $0 }.isEmpty)
    }

    /// 抽出に失敗した時は、同じ error を投げ直し、説明を 1 回だけ書くことを確かめる (飲み込んで空の本文を返すと、ページが足されないだけで気づけないため)。
    @Test func 失敗した時は同じerrorを投げ直し説明を1回書く() async {
        let writtenTexts = OSAllocatedUnfairLock<[String]>(initialState: [])
        await #expect(throws: TestExtractionError(description: "unknownError")) {
            try await ErrorReportingPageTextExtractor(
                pageTextExtractor: FailingPageTextExtractor(error: TestExtractionError(description: "unknownError")),
                writeFailure: { text in writtenTexts.withLock { $0.append(text) } }
            )
            .extractPageText(image: image)
        }
        #expect(writtenTexts.withLock { $0 } == ["本文の抽出に失敗した: unknownError"])
    }
}
