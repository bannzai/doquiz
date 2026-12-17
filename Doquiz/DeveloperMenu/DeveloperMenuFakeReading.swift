#if DEBUG
    import CoreGraphics

    /// 開発者メニューの「読書で偽の取り込みを使う」の切り替えを保存する、UserDefaults のキー。
    let developerMenuUsesFakeReadingKey = "developerMenuUsesFakeReading"

    /// 開発者メニューの「偽の取り込みを途中で止める」の切り替えを保存する、UserDefaults のキー。
    let developerMenuInterruptsFakeReadingKey = "developerMenuInterruptsFakeReading"

    /// 開発者メニューの「偽の取り込みを始めるのを遅らせる」の切り替えを保存する、UserDefaults のキー。
    let developerMenuDelaysFakeReadingStartKey = "developerMenuDelaysFakeReadingStart"

    /// 偽の取り込みを始めるのを遅らせる時に、取り込みが始まるまで待つ時間。
    ///
    /// 10 秒にしているのは、取り込みを始めている途中の本の画面 (戻るボタンが無く「読書を始める」と履歴への入口を押せない状態) を、
    /// UI テストが GitHub の runner の遅い Simulator でも始まる前に確かめ終えられるようにするため
    /// (UI テストの 1 回の問い合わせは 1 秒ほどかかり、確かめる問い合わせは 3 回)。
    let developerMenuFakeReadingStartDelay = Duration.seconds(10)

    /// 取り込みを始める前に決まった時間だけ待つ `ScreenCapture`。開発者メニューで偽の取り込みを始めるのを遅らせる時に、偽の取り込みを包む。
    ///
    /// 偽の取り込みはすぐに始まり、取り込みを始めている途中の本の画面を UI テストで確かめられないため、待つ時間を足す。
    struct DeveloperMenuDelayedStartScreenCapture: ScreenCapture {
        /// 待った後に始める取り込み。
        let screenCapture: any ScreenCapture
        /// 始める前に待つ時間。
        let startDelay: Duration

        /// `startDelay` だけ待ってから `screenCapture` を始める。待っている間にタスクが取り消された時は `CancellationError` を投げる。
        func start() async throws -> AsyncThrowingStream<CGImage, any Error> {
            try await Task.sleep(for: startDelay)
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
    ///   - delaysStart: true の時は、`developerMenuFakeReadingStartDelay` だけ待ってから取り込みを始める (取り込みを始めている途中の画面を確かめるため)
    func makeDeveloperMenuFakeScreenCapture(interrupts: Bool, delaysStart: Bool) -> any ScreenCapture {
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
        guard delaysStart else {
            return fakeScreenCapture
        }
        return DeveloperMenuDelayedStartScreenCapture(screenCapture: fakeScreenCapture, startDelay: developerMenuFakeReadingStartDelay)
    }
#endif
