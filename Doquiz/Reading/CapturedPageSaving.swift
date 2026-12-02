import CoreGraphics
import Foundation
import SwiftData

/// 取り込んだ画像が届くたびに本文を抽出し、読書の記録にページを足して保存する。画像の流れが終わるまで続ける。
///
/// - 抽出した本文は前後の空白と改行を除く。除いて空の時と、直前に足したページと同じ時は、ページを足さない
/// - 本の本文でない画面は、ページを足さずに `recordExcludedScreen` に渡す。doquiz が出ている間 (`isShowingDoquiz` が true) の画像は本文を抽出せずに除き、
///   抽出した本文が本文のページでない時と、行の過半が直前に足したページと同じ時は `capturedScreenExclusionReason` の理由で除く
/// - 本文の抽出に失敗した画像は、ページを足さずに次の画像へ進む (1 枚の失敗で読書を止めないため)
/// - 画像は本文の抽出に渡すだけで、ファイルにも保存データにも書かない
/// - 流れが error で終わった時 (取り込みが途中で止まった時) と、ページの保存に失敗した時は、その error を投げる。それまでに保存できたページは残り、保存できなかったページは残さない
/// - 呼び出したタスクが取り消された時は `CancellationError` を投げる
///
/// 冪等ではない: 届いた画像ごとにページを足すため、同じ画像の流れは 1 回だけ渡す。
/// - Parameters:
///   - currentDateTime: 今の日時を返す。ページを足すたびに呼び、取り込んだ日時にする
///   - isShowingDoquiz: 画像を受け取るたびに呼び、画面に doquiz (か、doquiz の上に出た iOS の表示) が出ているかを返す (アプリは `doquizIsShown`。
///     画面に doquiz が出ない取り込み (見本の録画・開発者メニューの偽の取り込み) では false を返す)
///   - recordExcludedScreen: ページにせずに除いた画面ごとに、除いた順に呼ぶ (品質チェックの報告に、何を除いたかを残すため)
///   - pauseAfterEachImage: 画像を 1 枚処理した後、次の画像を受け取るまで待つ時間 (同じページを繰り返し処理しないための間引き)
///   - keepPageImage: ページを足して保存できた時に、そのページの画像を渡して呼ぶ (開発者メニューで画像の入力を選んだ時に、画像をメモリに持つため。保存データには書かない)
///   - save: 保存先への書き込み。ページを足すたびに呼ぶ (アプリは `modelContext.save` を渡す。保存の失敗をテストで起こせるよう引数にしている)
func saveCapturedPages(
    capturedImages: AsyncThrowingStream<CGImage, any Error>,
    readingSession: ReadingSession,
    pageTextExtractor: any PageTextExtractor,
    modelContext: ModelContext,
    currentDateTime: () -> Date,
    isShowingDoquiz: () -> Bool,
    recordExcludedScreen: (ExcludedCapturedScreen) -> Void,
    pauseAfterEachImage: Duration,
    keepPageImage: (CGImage) -> Void,
    save: () throws -> Void
) async throws {
    var lastPageText: String?
    for try await capturedImage in capturedImages {
        if let pageText = try await pageTextToAdd(
            image: capturedImage,
            pageTextExtractor: pageTextExtractor,
            previousPageText: lastPageText,
            isShowingDoquiz: isShowingDoquiz,
            recordExcludedScreen: recordExcludedScreen
        ) {
            let capturedPage = CapturedPage(id: UUID(), capturedDateTime: currentDateTime(), text: pageText, readingSession: readingSession)
            modelContext.insert(capturedPage)
            do {
                try save()
            } catch {
                // 保存できなかったページを context に残すと、後の保存 (読書を終える・次の読書を始める) に混ざるため、取り除いてから投げる。
                modelContext.delete(capturedPage)
                throw error
            }
            lastPageText = pageText
            keepPageImage(capturedImage)
        }
        try await Task.sleep(for: pauseAfterEachImage)
    }
}

/// 画像 `image` から、ページとして足す本文を返す。足さない時は nil を返す。
///
/// 本文が空の時と、直前に足したページ `previousPageText` と同じ時と、抽出に失敗した時は、何も渡さずに nil を返す。
/// doquiz が出ている時 (本文を抽出しない) と、`capturedScreenExclusionReason` が理由を返した時は、除いた画面を `recordExcludedScreen` に渡して nil を返す。
/// 呼び出したタスクが取り消された時は `CancellationError` を投げる。
private func pageTextToAdd(
    image: CGImage,
    pageTextExtractor: any PageTextExtractor,
    previousPageText: String?,
    isShowingDoquiz: () -> Bool,
    recordExcludedScreen: (ExcludedCapturedScreen) -> Void
) async throws -> String? {
    if isShowingDoquiz() && pageTextExtractor is Never {
        recordExcludedScreen(ExcludedCapturedScreen(text: "", reason: .doquizShown))
        return nil
    }
    guard let pageText = try await extractedPageText(image: image, pageTextExtractor: pageTextExtractor), !pageText.isEmpty, pageText != previousPageText else {
        return nil
    }
    if let reason = capturedScreenExclusionReason(pageText: pageText, previousPageText: previousPageText) {
        recordExcludedScreen(ExcludedCapturedScreen(text: pageText, reason: reason))
        return nil
    }
    return pageText
}

/// 画像から抽出した本文を、前後の空白と改行を除いて返す。
///
/// 抽出に失敗した時は nil を返す。呼び出したタスクが取り消された時だけは、`CancellationError` を投げる。
private func extractedPageText(image: CGImage, pageTextExtractor: any PageTextExtractor) async throws -> String? {
    do {
        return try await pageTextExtractor.extractPageText(image: image).trimmingCharacters(in: .whitespacesAndNewlines)
    } catch let cancellationError as CancellationError {
        throw cancellationError
    } catch {
        return nil
    }
}

/// 読書中の画面で、画像を 1 枚処理した後に次の画像を受け取るまで待つ時間。
///
/// 1 秒にした理由: ページをめくる間隔は秒の単位で、1 秒に 1 回の文字認識でもページを取りこぼしにくく、届いた画面を全部文字認識するより処理が減るため。
/// 電池の消費への効果と、めくってから 1 秒未満で次へ進む読み方での取りこぼしは、実機で計測していない。
let readingPauseAfterEachImage = Duration.seconds(1)
