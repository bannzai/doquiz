#if DEBUG
    import AVFoundation
    import CoreGraphics

    /// 動画のファイルから、決まった間隔ごとの画面を順に流す `ScreenCapture`。
    ///
    /// 見本の読書の画面の録画を、実際の取り込みの代わりに取り込みの後の処理 (ページの見分け・本文の抽出・問いの作成) へ渡すのに使う (`runSampleReadingPipeline`)。
    /// 画面は、受け取り側が次を求めるたびに 1 枚ずつ動画から取り出す (全部を先に取り出すと、画面全体の画像がメモリに溜まるため)。
    /// 間隔ごとの画面の後に、動画の最後のフレームの画面を 1 枚渡す (実物の取り込みが、止める直前の画面を渡すのと同じ。
    /// 見本の録画は画面が変わった時にしかフレームを書かず、最後のページが落ち着いたフレームが動画の終わりの間際にあるため)。
    /// その後、`stop()` を呼んだ時と同じく流れが error を投げずに終わる。
    final class VideoScreenCapture: ScreenCapture {
        /// 流す動画のファイル。
        private let videoURL: URL
        /// 動画の中で、次の画面を取り出すまでの時間の間隔。
        ///
        /// 実物の取り込みは、ページを足す処理が 1 枚を処理して `readingPauseAfterEachImage` だけ待った後の最新の画面を渡すため、
        /// 同じ間隔で取り出すと、実物に近い画面の並びになる (本文の抽出にかかる時間の分だけ、実物の間隔はこれより長い)。
        private let frameInterval: Duration
        /// 次に取り出す画面の、動画の始めからの番号 (何回目の間隔か)。
        private var nextFrameNumber = 0
        /// 動画の最後のフレームの画面を渡した後かどうか。
        private var deliveredLastFrame = false
        /// `stop()` が呼ばれた後かどうか。
        private var isStopped = false
        /// `start()` が流れを返した回数。流れは、自分が返された時の値と違っていれば (始め直された後なら) 終わる。
        private var startCount = 0

        /// - Parameters:
        ///   - videoURL: 流す動画のファイル
        ///   - frameInterval: 動画の中で、次の画面を取り出すまでの時間の間隔
        init(videoURL: URL, frameInterval: Duration) {
            self.videoURL = videoURL
            self.frameInterval = frameInterval
        }

        /// 動画の始めから、`frameInterval` ごとの画面を順に渡す流れを返す。前に返した流れは、error を投げずに終わる。
        ///
        /// 動画を読めない時は AVFoundation の error を投げる。取り消し済みのタスクから呼ばれた時は `CancellationError` を投げる。
        /// 流れの途中で画面を取り出せなかった時は、流れがその error を投げて終わる (取り込みが途中で止まった時と同じ扱い)。
        func start() async throws -> AsyncThrowingStream<CGImage, any Error> {
            stop()
            try Task.checkCancellation()
            let asset = AVURLAsset(url: videoURL)
            let duration = try await asset.load(.duration)
            nextFrameNumber = 0
            deliveredLastFrame = false
            isStopped = false
            startCount += 1
            return AsyncThrowingStream { [self, startCount] in
                try await nextFrame(asset: asset, duration: duration, startCount: startCount)
            }
        }

        /// 残りの画面を渡さずに、`start()` が返した流れを error なしで終わらせる。何度呼んでも同じ結果になる。
        func stop() {
            isStopped = true
        }

        /// 流れの次の要素を返す。止めた後・始め直された後の前の流れ・動画の最後のフレームを渡した後には nil (流れの終わり) を返す。
        /// - Parameters:
        ///   - asset: 画面を取り出す動画
        ///   - duration: 動画の長さ
        ///   - startCount: この流れを返した時の `startCount`
        private func nextFrame(asset: AVURLAsset, duration: CMTime, startCount: Int) async throws -> CGImage? {
            // 600 は動画の時間の刻みの慣例の値で、24・25・30・60 fps のどのフレームの時刻も割り切れて表せるため。
            let frameTime = CMTime(seconds: frameInterval * nextFrameNumber / .seconds(1), preferredTimescale: 600)
            guard !isStopped, startCount == self.startCount, !deliveredLastFrame else {
                return nil
            }
            guard frameTime < duration else {
                deliveredLastFrame = true
                return nil // 壊した確認: 最後のフレームを渡さない
                // 動画の長さちょうどの時点はフレームの外になるため、刻みの 1 つ (1/600 秒) 前の時点の画面を取り出す。
                return try await videoFrameImage(asset: asset, frameTime: duration - CMTime(value: 1, timescale: 600))
            }
            nextFrameNumber += 1
            return try await videoFrameImage(asset: asset, frameTime: frameTime)
        }
    }

    /// `asset` の `frameTime` の時点の画面を返す。取り出せなかった時は AVFoundation の error を投げる。
    ///
    /// 時点の前後の許容を 0 にしているのは、近くのキーフレームに丸められて、取り出す画面が実行ごとに変わらないようにするため。
    nonisolated private func videoFrameImage(asset: AVURLAsset, frameTime: CMTime) async throws -> CGImage {
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        imageGenerator.requestedTimeToleranceBefore = .zero
        imageGenerator.requestedTimeToleranceAfter = .zero
        return try await imageGenerator.image(at: frameTime).image
    }
#endif
