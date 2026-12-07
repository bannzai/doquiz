#if DEBUG
    import Foundation
    import notify

    /// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) が、録画を始めた時に iOS Simulator の中へ送る Darwin notification の名前。
    /// workflow は `xcrun simctl spawn <端末> notifyutil -p <この名前>` で送る。
    nonisolated let sampleReadingRecordingStartedNotificationName = "app.bannzai.doquiz.sample-reading.recording-started"

    /// 録画が始まった合図を待つ上限。
    ///
    /// 20 秒は、録画の workflow で合図のログから録画が始まるまでの遅れの最大 (10.2 秒。run 47541867721) の 2 倍ほど。
    /// 録画の workflow の外 (CI の UI テスト・開発者メニューを手で開いた時) では合図が来ないため、この秒数だけ待ってから再生を始める。
    let sampleReadingRecordingStartedTimeout = Duration.seconds(20)

    /// 録画が始まった合図 (`sampleReadingRecordingStartedNotificationName`) を受け取る口。作った時から受け取り始める。
    struct SampleReadingRecordingStartedSignal {
        /// 合図が来るたびに値を流す列。
        let stream: AsyncStream<Void>
        /// 受け取りをやめる操作。
        let cancel: @Sendable () -> Void

        /// 合図が来るか、`timeout` が過ぎるまで待ち、受け取りをやめる。合図が来たら true、来なかったら false を返す。
        /// 待つ間にタスクが取り消された時も、受け取りをやめて false を返す。
        @discardableResult
        func wait(timeout: Duration) async -> Bool {
            defer { cancel() }
            return await withTaskGroup(of: Bool.self) { group in
                group.addTask {
                    for await _ in stream {
                        return true
                    }
                    return false
                }
                group.addTask {
                    try? await Task.sleep(for: timeout)
                    return false
                }
                // 2 つのタスクはどちらも値を返すため next() は nil にならない。nil の時 (タスクが無い時) は合図が来なかったことにする
                let received = await group.next() ?? false
                group.cancelAll()
                return received
            }
        }
    }

    /// 録画が始まった合図を受け取り始め、その口を返す。録画を始める合図のログより前に呼ぶ (後に呼ぶと、早く来た合図を取りこぼすため)。
    func sampleReadingRecordingStartedSignal() -> SampleReadingRecordingStartedSignal {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        var token: Int32 = 0
        // 登録に失敗した時は合図を受けられず、待ちの上限で再生を始める (その時は「started without recording signal」の行が出て、録画の workflow が録画を失敗にする)
        if notify_register_dispatch(sampleReadingRecordingStartedNotificationName, &token, DispatchQueue.main, { _ in continuation.yield() }) != NOTIFY_STATUS_OK {
            sampleReadingLogger.error("録画の開始の合図を受け取る登録に失敗した")
        }
        let registeredToken = token
        return SampleReadingRecordingStartedSignal(stream: stream) {
            notify_cancel(registeredToken)
            continuation.finish()
        }
    }
#endif
