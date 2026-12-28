#if DEBUG
    import CoreGraphics
    import Foundation
    import ImageIO
    import Observation

    /// 開発者メニューの「読書で偽の取り込みを使う」の切り替えを保存する、UserDefaults のキー。
    let developerMenuUsesFakeReadingKey = "developerMenuUsesFakeReading"

    /// 開発者メニューの「偽の取り込みを途中で止める」の切り替えを保存する、UserDefaults のキー。
    let developerMenuInterruptsFakeReadingKey = "developerMenuInterruptsFakeReading"

    /// 開発者メニューの「偽の取り込みを始める前に止める」の切り替えを保存する、UserDefaults のキー。
    let developerMenuHoldsFakeReadingStartKey = "developerMenuHoldsFakeReadingStart"

    /// 偽の取り込みを始める前に止めておく門。本の画面が 1 つ持ち、止めている間は門を開くボタンを出す。
    ///
    /// 取り込みを始めている途中の本の画面 (戻るボタンが無く「読書を始める」と履歴への入口を押せない状態) を、
    /// UI テストが確かめ終えるまで取り込みを始めさせないために使う (決まった時間だけ待つと、遅い Simulator で確かめ終える前に始まることがあるため)。
    @Observable
    final class DeveloperMenuFakeReadingStartGate {
        /// 偽の取り込みが、門が開くのを待っているか。
        private(set) var isWaiting = false
        /// 待っている偽の取り込みに、門が開いたことを知らせる流れの終わらせ口。待っていなければ nil。
        @ObservationIgnored private var openContinuation: AsyncStream<Void>.Continuation?

        /// `open` が呼ばれるか、呼んだタスクが取り消されるまで待つ。
        func wait() async {
            let (opened, openContinuation) = AsyncStream<Void>.makeStream()
            self.openContinuation = openContinuation
            isWaiting = true
            for await _ in opened {}
            isWaiting = false
            self.openContinuation = nil
        }

        /// 待っている偽の取り込みを始めさせる。待っていなければ何もしない。
        func open() {
            openContinuation?.finish()
        }
    }

    /// 門 (`DeveloperMenuFakeReadingStartGate`) が開くまで待ってから始める `ScreenCapture`。開発者メニューで偽の取り込みを始める前に止める時に、偽の取り込みを包む。
    struct DeveloperMenuHeldStartScreenCapture: ScreenCapture {
        /// 門が開いた後に始める取り込み。
        let screenCapture: any ScreenCapture
        /// 始める前に開くのを待つ門。
        let startGate: DeveloperMenuFakeReadingStartGate

        /// 門が開くまで待ってから `screenCapture` を始める。待っている間にタスクが取り消された時は `CancellationError` を投げる。
        func start() async throws -> AsyncThrowingStream<CGImage, any Error> {
            await startGate.wait()
            try Task.checkCancellation()
            return try await screenCapture.start()
        }

        /// `screenCapture` を止める。
        func stop() async {
            await screenCapture.stop()
        }
    }

    /// 偽の取り込みを途中で止める時に、画像の流れが投げる error。
    struct DeveloperMenuFakeReadingInterruption: Error {}

    /// 開発者メニューで偽の取り込みに切り替えた読書で、どの画像からも抽出されたことにする本文。
    ///
    /// 句読点を入れているのは、本文のページの判定 (`isBodyPageText`) を通り、ページとして足されるようにするため。
    let developerMenuFakeReadingPageText = "灯台守は毎朝、霧の濃さを日誌に書きとめた。"

    /// 開発者メニューで偽の取り込みに切り替えた読書で使う、画像を 2 枚流す偽の取り込みを作る。
    ///
    /// 画面の取り込みは iOS Simulator で動かないため、読書を始めてから終えるまでの流れを Simulator と UI テストで確かめるのに使う
    /// (`documents/adr/0001-verify-on-external-machines.md`)。画像の中身は読まれない (本文は `developerMenuFakeReadingPageText` に決まっている) ため、1×1 の画像にしている。
    /// - Parameters:
    ///   - interrupts: true の時は、画像を 2 枚流した後に流れが error を投げて終わる (取り込みが途中で止まった時の画面を確かめるため)
    ///   - startGate: nil でない時は、この門が開くまで取り込みを始めない (取り込みを始めている途中の画面を確かめるため)
    func makeDeveloperMenuFakeScreenCapture(interrupts: Bool, startGate: DeveloperMenuFakeReadingStartGate?) -> any ScreenCapture {
        let fakeScreenCapture = FakeScreenCapture(
            images: (0..<2).compactMap { _ in
                CGContext(
                    data: nil,
                    width: 1,
                    height: 1,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                )?.makeImage()
            },
            startError: nil,
            interruptionError: interrupts ? DeveloperMenuFakeReadingInterruption() : nil
        )
        guard let startGate else {
            return fakeScreenCapture
        }
        return DeveloperMenuHeldStartScreenCapture(screenCapture: fakeScreenCapture, startGate: startGate)
    }

    /// 画面の画像を置いたディレクトリの絶対パスを、起動時にアプリへ渡す環境変数の名前。
    ///
    /// iOS Simulator の runtime には ScreenCaptureKit の本体が無く、アプリが他のアプリの画面を取り込めない。UI テストが撮った他のアプリの画面をこの環境変数で渡し、
    /// 取り込みより後 (本文の抽出・ページの保存・問いの作成) を実物で動かす (`DoquizUITests/RealReadingTests.swift`)。
    nonisolated let screenImagesDirectoryEnvironmentKey = "DOQUIZ_SCREEN_IMAGES_DIRECTORY"

    /// 画面の画像のファイルを、画像として読めなかった時の error。
    nonisolated struct UnreadableScreenImageError: Error, Equatable {
        /// 読めなかったファイルの名前。
        let fileName: String
    }

    /// `directoryURL` の PNG を、ファイル名の昇順 (取り込まれた順とみなす) で読んで返す。ディレクトリか PNG を読めない時は error を投げる。
    func loadScreenImages(directoryURL: URL) throws -> [CGImage] {
        try FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "png" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { fileURL in
                guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw UnreadableScreenImageError(fileName: fileURL.lastPathComponent)
                }
                return image
            }
    }

    /// 環境変数 `screenImagesDirectoryEnvironmentKey` のディレクトリの画像を順に流す取り込みを作る。環境変数が無い時は nil。
    /// 画像を読めない時は、始める時にその error を投げる取り込みを返す。
    func makeScreenImagesScreenCapture(environment: [String: String]) -> (any ScreenCapture)? {
        guard let directoryPath = environment[screenImagesDirectoryEnvironmentKey] else {
            return nil
        }
        do {
            return FakeScreenCapture(
                images: try loadScreenImages(directoryURL: URL(filePath: directoryPath)),
                startError: nil,
                interruptionError: nil
            )
        } catch {
            return FakeScreenCapture(images: [], startError: error, interruptionError: nil)
        }
    }
#endif
