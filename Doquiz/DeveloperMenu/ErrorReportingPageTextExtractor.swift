#if DEBUG
    import CoreGraphics
    import Foundation

    /// 本文の抽出に失敗した時に、失敗の説明を書いてから同じ error を投げ直す `PageTextExtractor`。
    ///
    /// ページを足す処理 (`saveCapturedPages`) は抽出の失敗を飛ばして次の画像へ進むため、品質チェックでページが 0 になった時に、
    /// 抽出に失敗したのか本文が空だったのかを出力で見分けるために包む。
    nonisolated struct ErrorReportingPageTextExtractor: PageTextExtractor {
        /// 包む抽出。
        let pageTextExtractor: any PageTextExtractor
        /// 失敗の説明を書く先。コマンドは標準エラーに書き、テストは書いた説明を集める。
        let writeFailure: @Sendable (_ text: String) -> Void

        /// `pageTextExtractor` で抽出した本文をそのまま返す。失敗した時は説明を `writeFailure` に渡して、同じ error を投げる。
        func extractPageText(image: CGImage) async throws -> String {
            do {
                return try await pageTextExtractor.extractPageText(image: image)
            } catch {
                writeFailure("本文の抽出に失敗した: \(error)")
                throw error
            }
        }
    }
#endif
