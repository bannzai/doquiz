import CoreGraphics
import Foundation
import SwiftData

/// 取り込んだ画像が届くたびに本文を抽出し、読書の記録にページを足して保存する。画像の流れが終わるまで続ける。
///
/// - 抽出した本文は前後の空白と改行を除く。除いて空の時と、直前に足したページと同じ時は、ページを足さない
/// - 本の本文でない画面は、ページを足さずに `recordExcludedScreen` に渡す。抽出した本文が本文のページでない時と、直前に足したページと同じページの時は
///   `capturedScreenExclusionReason` の理由で除く。doquiz が出ている間の画面は、`capturedImages` に渡す前に `imagesShownOutsideDoquiz` で除く
/// - 本文の抽出に失敗した画像は、ページを足さずに次の画像へ進む (1 枚の失敗で読書を止めないため)
/// - 画像は本文の抽出と `recordCapturedImage` に渡すだけで、この関数はファイルにも保存データにも書かない
/// - 流れが error で終わった時 (取り込みが途中で止まった時) と、ページの保存に失敗した時は、その error を投げる。それまでに保存できたページは残り、保存できなかったページは残さない
/// - 呼び出したタスクが取り消された時は `CancellationError` を投げる
///
/// 冪等ではない: 届いた画像ごとにページを足すため、同じ画像の流れは 1 回だけ渡す。
/// - Parameters:
///   - currentDateTime: 今の日時を返す。ページを足すたびに呼び、取り込んだ日時にする
///   - recordExcludedScreen: ページにせずに除いた画面ごとに、除いた順に呼ぶ (品質チェックの報告に、何を除いたかを残すため)
///   - pauseAfterEachImage: 画像を 1 枚処理した後、次の画像を受け取るまで待つ時間 (同じページを繰り返し処理しないための間引き)
///   - recordCapturedImage: 画像を受け取るたびに、本文を抽出する前に、受け取った順に呼ぶ。ページにしなかった画像も渡す
///     (開発者メニューでフィードバックを ON にした時に、受け取った画面を動画に残し、Mac で同じ画面の並びから問いを作り直すため。`FeedbackVideoRecorder`)
///   - keepPageImage: ページを足して保存できた時に、そのページの画像を渡して呼ぶ (開発者メニューで画像の入力を選んだ時に、画像をメモリに持つため。保存データには書かない)
///   - save: 保存先への書き込み。ページを足すたびに呼ぶ (アプリは `modelContext.save` を渡す。保存の失敗をテストで起こせるよう引数にしている)
func saveCapturedPages(
    capturedImages: AsyncThrowingStream<CGImage, any Error>,
    readingSession: ReadingSession,
    pageTextExtractor: any PageTextExtractor,
    modelContext: ModelContext,
    currentDateTime: () -> Date,
    recordExcludedScreen: (ExcludedCapturedScreen) -> Void,
    pauseAfterEachImage: Duration,
    recordCapturedImage: (CGImage) -> Void,
    keepPageImage: (CGImage) -> Void,
    save: () throws -> Void
) async throws {
    var lastPageText: String?
    for try await capturedImage in capturedImages {
        recordCapturedImage(capturedImage)
        if let pageText = try await pageTextToAdd(
            image: capturedImage,
            pageTextExtractor: pageTextExtractor,
            previousPageText: lastPageText,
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

/// 取り込んだ画像の流れ `capturedImages` から、doquiz が出ている間に届いた画像を除いた流れを返す。
///
/// 画像は届いたらすぐに受け取り、その時に `isShowingDoquiz` を呼ぶ。true の時は本文を抽出せずに `doquizShown` の除いた画面として `recordExcludedScreen` に渡す。
/// すぐに受け取るのは、ページを足す処理の待ち (`saveCapturedPages` の `pauseAfterEachImage`) の間に溜まった画像を後から判定すると、
/// doquiz が出ていた時の画像を背面に移った後に判定してしまうためと、待ちの後の時刻で判定すると、背面に移った直後に画面に出た読書アプリのページを
/// doquiz の画面とみなしてしまうため (取り込みは画面が変わらない間は新しい画像を送らず、そのページの画像が 1 枚だけになることがある。出典: https://developer.apple.com/documentation/screencapturekit/scframestatus の idle)。
///
/// 返す流れは、受け取りが遅い間に届いた画像を最新の 1 枚だけ残す (取り込みの実物 `ScreenCapture.start()` と同じ扱い)。`capturedImages` が終わると返す流れも終わり、
/// error で終わると同じ error で終わる。返す流れの受け取りをやめる (受け取るタスクが取り消される) と、`capturedImages` の受け取りもやめる。
func imagesShownOutsideDoquiz(
    capturedImages: AsyncThrowingStream<CGImage, any Error>,
    isShowingDoquiz: @escaping () -> Bool,
    recordExcludedScreen: @escaping (ExcludedCapturedScreen) -> Void
) -> AsyncThrowingStream<CGImage, any Error> {
    // 受け取りが遅い間の画像を溜め続けないため、取り込みの実物と同じく最新の 1 枚だけ残す。
    let outsideDoquizImages = AsyncThrowingStream.makeStream(of: CGImage.self, throwing: (any Error).self, bufferingPolicy: .bufferingNewest(1))
    let relay = Task {
        do {
            for try await capturedImage in capturedImages {
                if isShowingDoquiz() {
                    recordExcludedScreen(ExcludedCapturedScreen(text: "", reason: .doquizShown))
                } else {
                    outsideDoquizImages.continuation.yield(capturedImage)
                }
            }
            outsideDoquizImages.continuation.finish()
        } catch {
            outsideDoquizImages.continuation.finish(throwing: error)
        }
    }
    outsideDoquizImages.continuation.onTermination = { _ in relay.cancel() }
    return outsideDoquizImages.stream
}

/// 画像 `image` から、ページとして足す本文を返す。足さない時は nil を返す。
///
/// 本文が空の時と、直前に足したページ `previousPageText` と同じ時と、抽出に失敗した時は、何も渡さずに nil を返す。
/// `capturedScreenExclusionReason` が理由を返した時は、除いた画面を `recordExcludedScreen` に渡して nil を返す。
/// 呼び出したタスクが取り消された時は `CancellationError` を投げる。
private func pageTextToAdd(
    image: CGImage,
    pageTextExtractor: any PageTextExtractor,
    previousPageText: String?,
    recordExcludedScreen: (ExcludedCapturedScreen) -> Void
) async throws -> String? {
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
