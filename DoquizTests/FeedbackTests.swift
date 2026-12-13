import AVFoundation
import Compression
import CoreGraphics
import Foundation
import StoreKit
import SwiftData
import Testing

@testable import Doquiz

/// 配り方の見分け (`appDistribution`) と、開発者メニューの入口・フィードバックの動画を出すかの判定を、3 つの配り方 (開発用・TestFlight・App Store) で確かめる。
@MainActor struct AppDistributionTests {
    /// DEBUG のビルドは、署名の環境によらず開発用のビルドになることを確かめる。
    @Test(arguments: [nil, AppStore.Environment.sandbox, .production, .xcode])
    func 開発用のビルドは署名の環境によらず開発用(appTransactionEnvironment: AppStore.Environment?) {
        #expect(appDistribution(isDevelopmentBuild: true, appTransactionEnvironment: appTransactionEnvironment) == .development)
    }

    /// 配るビルドで署名の環境が sandbox の時は TestFlight になることを確かめる。
    @Test func 配るビルドで署名がsandboxならTestFlight() {
        #expect(appDistribution(isDevelopmentBuild: false, appTransactionEnvironment: .sandbox) == .testFlight)
    }

    /// 配るビルドで署名の環境が production の時、Xcode の StoreKit のテストの時、署名の情報を取れなかった時は、App Store になることを確かめる。
    @Test(arguments: [nil, AppStore.Environment.production, .xcode])
    func 配るビルドでsandbox以外と見分けられない時はAppStore(appTransactionEnvironment: AppStore.Environment?) {
        #expect(appDistribution(isDevelopmentBuild: false, appTransactionEnvironment: appTransactionEnvironment) == .appStore)
    }

    /// 開発者メニューの入口は、開発用のビルドと TestFlight だけに出ることを確かめる。
    @Test func 開発者メニューの入口は開発用とTestFlightだけ() {
        #expect(showsDeveloperMenu(appDistribution: .development))
        #expect(showsDeveloperMenu(appDistribution: .testFlight))
        #expect(!showsDeveloperMenu(appDistribution: .appStore))
    }

    /// フィードバックの動画は、機能が ON で、開発用のビルドか TestFlight の時だけ残すことを確かめる。
    /// App Store の配り方では、ON を保存していても残さない (取り込んだ画像を保存しない決まりを App Store のビルドで守る)。
    @Test func 動画を残すのはONで開発用かTestFlightの時だけ() {
        #expect(recordsFeedbackVideo(isFeedbackEnabled: true, appDistribution: .development))
        #expect(recordsFeedbackVideo(isFeedbackEnabled: true, appDistribution: .testFlight))
        #expect(!recordsFeedbackVideo(isFeedbackEnabled: true, appDistribution: .appStore))
        for distribution in [AppDistribution.development, .testFlight, .appStore] {
            #expect(!recordsFeedbackVideo(isFeedbackEnabled: false, appDistribution: distribution))
        }
    }

    /// テストのビルド (DEBUG) では、見分ける前の配り方と `loadAppDistribution` が開発用のビルドを返すことを確かめる。
    @Test func テストのビルドは開発用() async {
        #expect(appDistributionBeforeLoading == .development)
        #expect(await loadAppDistribution() == .development)
    }
}

/// フィードバックの動画を書く `FeedbackVideoRecorder` と、動画を消す時を確かめる。
@MainActor struct FeedbackRecordingTests {
    /// テストごとの、動画を置くディレクトリ。名前の空白は、アプリの置き場 (`Application Support`) と同じく空白のあるパスで動くことを確かめるため。
    private let directoryURL = URL.temporaryDirectory.appending(path: "Feedback Recording Tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// 動画の画面の大きさが、偶数に切り上げ、64 を下限にした大きさになることを確かめる。
    @Test func 動画の画面の大きさは偶数で64以上() {
        #expect(feedbackVideoCanvasSize(imageWidth: 1206, imageHeight: 2622) == (width: 1206, height: 2622))
        #expect(feedbackVideoCanvasSize(imageWidth: 1205, imageHeight: 2621) == (width: 1206, height: 2622))
        #expect(feedbackVideoCanvasSize(imageWidth: 1, imageHeight: 1) == (width: 64, height: 64))
        #expect(feedbackVideoCanvasSize(imageWidth: 63, imageHeight: 200) == (width: 64, height: 200))
    }

    /// 書いた動画を `VideoScreenCapture` で読み戻すと、書いた画面の並び (色と順) が届くことを確かめる (Mac で同じ動画から問いを作り直せることの根拠)。
    @Test func 書いた動画を読み戻すと同じ画面の並びが届く() async throws {
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        let recorder = FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
        let startDateTime = Date(timeIntervalSince1970: 1_000_000)
        let colors: [(red: Double, green: Double, blue: Double)] = [(1, 0, 0), (0, 1, 0), (0, 0, 1)]
        for (index, color) in colors.enumerated() {
            recorder.append(
                image: try makeSolidColorImage(width: 320, height: 640, color: color),
                capturedDateTime: startDateTime.addingTimeInterval(Double(index) * 2)
            )
        }
        await recorder.finish(finishedDateTime: startDateTime.addingTimeInterval(6))
        #expect(FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))
        var readColors: [(red: Double, green: Double, blue: Double)] = []
        for try await image in try await VideoScreenCapture(videoURL: fileURL, frameInterval: .seconds(1)).start() {
            #expect(image.width == 320 && image.height == 640)
            readColors.append(try centerColor(image: image))
        }
        // 2 秒ごとに書いた 3 枚を、6 秒まで 1 秒ごとに読むと、各色が 2 回ずつ並ぶ (最後の時点は動画の最後のフレーム)。
        let expectedColorIndexes = [0, 0, 1, 1, 2, 2, 2]
        #expect(readColors.count == expectedColorIndexes.count)
        // H.264 は色を変える (読み戻した 7 枚のうち 3 枚で、緑の成分が元の色から 0.2 以上ずれることを CI で観測した) ため、読んだ色に最も近い色で比べる。
        #expect(
            readColors.map { readColor in
                colors.indices.min { lhs, rhs in
                    colorDistance(lhs: readColor, rhs: colors[lhs]) < colorDistance(lhs: readColor, rhs: colors[rhs])
                }
            } == expectedColorIndexes,
            "\(readColors)"
        )
    }

    /// 開発者メニューの偽の取り込みの画像 (1 × 1) を書いても、読める動画になることを確かめる。
    @Test func 偽の取り込みの1x1の画像でも動画になる() async throws {
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        let recorder = FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
        let startDateTime = Date()
        recorder.append(image: try makeSolidColorImage(width: 1, height: 1, color: (1, 1, 1)), capturedDateTime: startDateTime)
        recorder.append(image: try makeSolidColorImage(width: 1, height: 1, color: (0, 0, 0)), capturedDateTime: startDateTime.addingTimeInterval(1))
        await recorder.finish(finishedDateTime: startDateTime.addingTimeInterval(2))
        var imageCount = 0
        for try await image in try await VideoScreenCapture(videoURL: fileURL, frameInterval: .seconds(1)).start() {
            #expect(image.width == 64 && image.height == 64)
            imageCount += 1
        }
        #expect(imageCount > 0)
    }

    /// 途中で大きさの違う画像 (端末を回した時) を書いても、最初の大きさの読める動画になり、横長の画像が縦横の比のまま中央に入って上下が黒になることを確かめる。
    @Test func 途中で大きさが変わっても最初の大きさの動画になる() async throws {
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        let recorder = FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
        let startDateTime = Date()
        recorder.append(image: try makeSolidColorImage(width: 200, height: 400, color: (1, 0, 0)), capturedDateTime: startDateTime)
        recorder.append(image: try makeSolidColorImage(width: 400, height: 200, color: (0, 1, 0)), capturedDateTime: startDateTime.addingTimeInterval(1))
        await recorder.finish(finishedDateTime: startDateTime.addingTimeInterval(2))
        var images: [CGImage] = []
        for try await image in try await VideoScreenCapture(videoURL: fileURL, frameInterval: .seconds(1)).start() {
            images.append(image)
        }
        #expect(!images.isEmpty)
        #expect(images.allSatisfy { $0.width == 200 && $0.height == 400 })
        // 400 × 200 の画像は 200 × 100 に縮み、上から 150 画素目から 250 画素目に入る。H.264 で色が少し変わるため、緑の強さで見分ける。
        let landscapeImage = try #require(images.last)
        for (x, y, isGreen) in [(100, 200, true), (10, 200, true), (190, 200, true), (100, 50, false), (100, 350, false)] {
            let color = try pixelColor(image: landscapeImage, x: x, y: y)
            #expect((color.green > 0.5) == isGreen, "(\(x), \(y)) \(color)")
            #expect(color.red < 0.5 && color.blue < 0.5, "(\(x), \(y)) \(color)")
        }
    }

    /// 1 枚も書かずに終えた時は、動画のファイルを残さないことを確かめる。
    @Test func 画像を書かずに終えるとファイルを残さない() async {
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        await FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL).finish(finishedDateTime: Date())
        #expect(!FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))
    }

    /// 動画を置くディレクトリを作れない時 (同じ名前のファイルがある時) は、読書を止めずに失敗を覚え、動画を残さないことを確かめる。
    @Test func 動画を書けない時は失敗を覚えて動画を残さない() async throws {
        try Data("file".utf8).write(to: directoryURL.deletingLastPathComponent().appending(path: directoryURL.lastPathComponent, directoryHint: .notDirectory))
        let recorder = FeedbackVideoRecorder(
            directoryURL: directoryURL,
            fileURL: feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        )
        #expect(!recorder.hasFailed)
        #expect(showsFeedbackRecordingNotice(feedbackVideoRecorder: recorder))
        recorder.append(image: try makeSolidColorImage(width: 64, height: 64, color: (1, 0, 0)), capturedDateTime: Date())
        #expect(recorder.hasFailed)
        #expect(!showsFeedbackRecordingNotice(feedbackVideoRecorder: recorder))
        #expect(!showsFeedbackRecordingNotice(feedbackVideoRecorder: nil))
        await recorder.finish(finishedDateTime: Date())
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).isEmpty)
    }

    /// 前に書いた画面と同じ日時か、前の日時の画面は書かず、動画が読めるままであることを確かめる。
    @Test func 日時が進まない画面は書かない() async throws {
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: UUID())
        let recorder = FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
        let startDateTime = Date(timeIntervalSince1970: 1_000_000)
        recorder.append(image: try makeSolidColorImage(width: 64, height: 64, color: (1, 0, 0)), capturedDateTime: startDateTime.addingTimeInterval(2))
        for elapsedSeconds in [2.0, 1.0] {
            recorder.append(
                image: try makeSolidColorImage(width: 64, height: 64, color: (0, 0, 1)),
                capturedDateTime: startDateTime.addingTimeInterval(elapsedSeconds)
            )
        }
        #expect(!recorder.hasFailed)
        await recorder.finish(finishedDateTime: startDateTime.addingTimeInterval(4))
        var readColors: [(red: Double, green: Double, blue: Double)] = []
        for try await image in try await VideoScreenCapture(videoURL: fileURL, frameInterval: .seconds(1)).start() {
            readColors.append(try centerColor(image: image))
        }
        #expect(!readColors.isEmpty)
        #expect(readColors.allSatisfy { $0.red > $0.blue }, "\(readColors)")
    }

    /// 読書中にアプリが終了した時のように、書き終えていない動画は、送る動画の置き場に無く、次に動画を消す時に消えることを確かめる。
    @Test func 書き終えていない動画は送る動画にならず次に消える() throws {
        let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(), endedDateTime: nil, book: nil)
        let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: readingSession.id)
        let recorder = FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
        recorder.append(image: try makeSolidColorImage(width: 64, height: 64, color: (1, 0, 0)), capturedDateTime: Date())
        #expect(!recorder.hasFailed)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)))
        // 起動した時に途中のファイルがある形を、書き手に頼らずに作る (書き手がファイルを作る時刻は文書に無いため)。
        try Data("writing".utf8).write(to: feedbackRecordingWritingFileURL(fileURL: fileURL))
        deleteFeedbackRecordingsNotKept(isFeedbackEnabled: true, appDistribution: .testFlight, directoryURL: directoryURL, readingSessions: [readingSession])
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).isEmpty)
    }

    /// 動画のディレクトリが、iCloud のバックアップから外れていることを確かめる。
    @Test func 動画のディレクトリはバックアップから外れる() throws {
        try prepareFeedbackRecordingsDirectory(directoryURL: directoryURL)
        // 2 回呼んでも同じ状態になる。
        try prepareFeedbackRecordingsDirectory(directoryURL: directoryURL)
        #expect(try directoryURL.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    /// 消す動画は、始めた日時が新しい順に残す数より後の読書の動画と、消した読書の動画と、読書の記録の名前でないファイルであることを確かめる。
    @Test func 消す動画は古い読書と消した読書の動画() {
        let baseDateTime = Date(timeIntervalSince1970: 1_000_000)
        let readingSessions = (0..<5).map { index in
            ReadingSession(id: UUID(), startedDateTime: baseDateTime.addingTimeInterval(Double(index) * 60), endedDateTime: nil, book: nil)
        }
        let deletedReadingSessionID = UUID()
        #expect(
            Set(
                feedbackRecordingFileURLsToDelete(
                    directoryURL: directoryURL,
                    recordingFileURLs: (readingSessions.map(\.id) + [deletedReadingSessionID]).map {
                        feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: $0)
                    } + [directoryURL.appending(path: "unknown.mp4")],
                    readingSessions: readingSessions,
                    keptReadingSessionCount: 3
                )
                .map(\.lastPathComponent)
            )
                == Set(
                    [readingSessions[0].id, readingSessions[1].id, deletedReadingSessionID].map { "\($0.uuidString).mp4" } + ["unknown.mp4"]
                )
        )
    }

    /// 新しい読書の動画を始めると、残す数を超えた古い読書の動画が消え、新しい読書を含む直近の読書の動画が残ることを、ファイルで確かめる。
    @Test func 新しい読書を始めると古い読書の動画が消える() async throws {
        let baseDateTime = Date(timeIntervalSince1970: 1_000_000)
        let readingSessions = (0..<(feedbackRecordingKeptReadingSessionCount + 1)).map { index in
            ReadingSession(id: UUID(), startedDateTime: baseDateTime.addingTimeInterval(Double(index) * 60), endedDateTime: nil, book: nil)
        }
        for readingSession in readingSessions.dropLast() {
            try await writeOneFrameRecording(readingSessionID: readingSession.id)
        }
        let recorder = try #require(
            startFeedbackVideoRecording(
                isFeedbackEnabled: true,
                appDistribution: .testFlight,
                readingSession: readingSessions[feedbackRecordingKeptReadingSessionCount],
                readingSessions: readingSessions,
                directoryURL: directoryURL
            )
        )
        recorder.append(image: try makeSolidColorImage(width: 64, height: 64, color: (1, 0, 0)), capturedDateTime: Date())
        await recorder.finish(finishedDateTime: Date())
        #expect(
            Set(feedbackRecordingFileURLs(directoryURL: directoryURL).map(\.lastPathComponent))
                == Set(readingSessions.dropFirst().map { "\($0.id.uuidString).mp4" })
        )
    }

    /// 残す数の動画がある時に、読書の記録を読み出せない (nil) か、新しい読書が端末の時計のずれで前の読書より古い日時になると、新しい動画を作らず、前の動画がそのまま残ることを確かめる。
    @Test(arguments: [false, true])
    func 残す読書に入ると分からない時は動画を作らない(loadsReadingSessions: Bool) async throws {
        let baseDateTime = Date(timeIntervalSince1970: 1_000_000)
        let keptReadingSessions = (1...feedbackRecordingKeptReadingSessionCount).map { index in
            ReadingSession(id: UUID(), startedDateTime: baseDateTime.addingTimeInterval(Double(index) * 60), endedDateTime: nil, book: nil)
        }
        for readingSession in keptReadingSessions {
            try await writeOneFrameRecording(readingSessionID: readingSession.id)
        }
        let newReadingSession = ReadingSession(id: UUID(), startedDateTime: baseDateTime, endedDateTime: nil, book: nil)
        #expect(
            startFeedbackVideoRecording(
                isFeedbackEnabled: true,
                appDistribution: .testFlight,
                readingSession: newReadingSession,
                readingSessions: loadsReadingSessions ? keptReadingSessions + [newReadingSession] : nil,
                directoryURL: directoryURL
            ) == nil
        )
        #expect(
            Set(feedbackRecordingFileURLs(directoryURL: directoryURL).map(\.lastPathComponent))
                == Set(keptReadingSessions.map { "\($0.id.uuidString).mp4" })
        )
    }

    /// 読書の画面と同じ順 (動画を始める → 取り込んだ画面を渡す → 終える) で呼んだ時、機能が OFF の時と App Store の配り方の時は動画のファイルが作られず、
    /// ON で開発用か TestFlight の時だけ、その読書の動画のファイルができることを確かめる。
    @Test(arguments: [
        (false, AppDistribution.development, false), (false, .testFlight, false), (false, .appStore, false),
        (true, .appStore, false), (true, .testFlight, true), (true, .development, true),
    ])
    func 残さない時は読書をしても動画のファイルが作られない(isFeedbackEnabled: Bool, distribution: AppDistribution, createsFile: Bool) async throws {
        let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(timeIntervalSince1970: 1_000_000), endedDateTime: nil, book: nil)
        let recorder = startFeedbackVideoRecording(
            isFeedbackEnabled: isFeedbackEnabled,
            appDistribution: distribution,
            readingSession: readingSession,
            readingSessions: [readingSession],
            directoryURL: directoryURL
        )
        recorder?.append(image: try makeSolidColorImage(width: 64, height: 64, color: (1, 0, 0)), capturedDateTime: Date())
        await recorder?.finish(finishedDateTime: Date())
        #expect(
            feedbackRecordingFileURLs(directoryURL: directoryURL).map(\.lastPathComponent)
                == (createsFile ? ["\(readingSession.id.uuidString).mp4"] : [])
        )
    }

    /// フィードバックの機能が OFF の時と App Store の配り方と分かった時は、アプリを開いた時に動画が全部消え、ON で TestFlight の時と、ON で配り方を見分けられなかった時 (nil) は
    /// 直近の読書の動画が残ることを確かめる。
    @Test(
        arguments: [
            (false, AppDistribution.testFlight, true), (false, nil, true), (true, .appStore, true),
            (true, .testFlight, false), (true, .development, false), (true, nil, false),
        ] as [(Bool, AppDistribution?, Bool)])
    func 残さない時はアプリを開くと動画が全部消える(isFeedbackEnabled: Bool, distribution: AppDistribution?, deletesAll: Bool) async throws {
        let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(), endedDateTime: nil, book: nil)
        try await writeOneFrameRecording(readingSessionID: readingSession.id)
        deleteFeedbackRecordingsNotKept(
            isFeedbackEnabled: isFeedbackEnabled,
            appDistribution: distribution,
            directoryURL: directoryURL,
            readingSessions: [readingSession]
        )
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).isEmpty == deletesAll)
    }

    /// 読書の記録を読み出せなかった時 (nil) は、残す読書が分からないため動画を消さず、読み出せて 1 件も無い時は消すことを確かめる。
    @Test func 読書の記録を読み出せない時は動画を消さない() async throws {
        try await writeOneFrameRecording(readingSessionID: UUID())
        deleteFeedbackRecordingsNotKept(isFeedbackEnabled: true, appDistribution: .testFlight, directoryURL: directoryURL, readingSessions: nil)
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).count == 1)
        deleteFeedbackRecordingsNotKept(isFeedbackEnabled: true, appDistribution: .testFlight, directoryURL: directoryURL, readingSessions: [])
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).isEmpty)
    }

    /// 起動した時の処理で、送るために作ったファイルが配り方を問わず消え、動画は残さない時だけ全部消え、見分けられなかった配り方 (nil) を App Store として返すことを確かめる。
    @Test(arguments: [(AppDistribution.testFlight, AppDistribution.testFlight, 1), (.appStore, .appStore, 0), (nil, .appStore, 1)] as [(AppDistribution?, AppDistribution, Int)])
    func 起動すると送ったファイルと残さない動画が消える(loadedDistribution: AppDistribution?, returnedDistribution: AppDistribution, remainingRecordingCount: Int) async throws {
        let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(), endedDateTime: nil, book: nil)
        try await writeOneFrameRecording(readingSessionID: readingSession.id)
        let sharedFileURL = directoryURL.appending(path: "\(feedbackDirectoryName(createdDateTime: Date())).zip")
        try Data("file".utf8).write(to: sharedFileURL)
        #expect(
            await prepareFeedbackAtLaunch(
                isFeedbackEnabled: true,
                recordingsDirectoryURL: directoryURL,
                workingDirectoryURL: directoryURL,
                readingSessions: { [readingSession] },
                loadAppDistribution: { loadedDistribution }
            ) == returnedDistribution
        )
        #expect(!FileManager.default.fileExists(atPath: sharedFileURL.path(percentEncoded: false)))
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).count == remainingRecordingCount)
    }

    /// 開発者メニューで OFF にした時の消し方 (`deleteAllFeedbackFiles`) で、動画と送るために作ったファイルが全部消えることを確かめる。
    @Test func 機能をOFFにすると動画と送ったファイルが全部消える() async throws {
        for _ in 0..<2 {
            try await writeOneFrameRecording(readingSessionID: UUID())
        }
        #expect(feedbackRecordingFileURLs(directoryURL: directoryURL).count == 2)
        try Data("file".utf8).write(to: directoryURL.appending(path: "\(feedbackDirectoryName(createdDateTime: Date())).zip"))
        deleteAllFeedbackFiles(recordingsDirectoryURL: directoryURL, workingDirectoryURL: directoryURL)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directoryURL.path(percentEncoded: false)).isEmpty)
    }

    /// 読書の記録 `readingSessionID` の、1 フレームだけの動画を `directoryURL` に書く。
    private func writeOneFrameRecording(readingSessionID: UUID) async throws {
        let recorder = FeedbackVideoRecorder(
            directoryURL: directoryURL,
            fileURL: feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: readingSessionID)
        )
        recorder.append(image: try makeSolidColorImage(width: 64, height: 64, color: (0, 0, 1)), capturedDateTime: Date())
        await recorder.finish(finishedDateTime: Date())
    }
}

/// 読書の取り込みの経路 (`saveCapturedPages`) で、届いた画面が動画を書く処理 (`recordCapturedImage`) に渡ることを確かめる。
@MainActor struct FeedbackCaptureRoutingTests {
    /// ページにした画面も、ページにしなかった画面 (同じ本文の繰り返し) も、届いた順に動画を書く処理へ渡ることを確かめる。
    @Test func 届いた画面が全部動画を書く処理に渡る() async throws {
        let modelContext = ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(), endedDateTime: nil, book: nil)
        modelContext.insert(readingSession)
        // 幅で本文を決める。9 と 10 の幅の画像は同じ本文で、10 の幅の画像はページにしない。
        let images = try [8, 9, 10].map { try makeSolidColorImage(width: $0, height: 8, color: (1, 0, 0)) }
        var recordedImageWidths: [Int] = []
        try await saveCapturedPages(
            capturedImages: AsyncThrowingStream { continuation in
                for image in images {
                    continuation.yield(image)
                }
                continuation.finish()
            },
            readingSession: readingSession,
            pageTextExtractor: WidthPageTextExtractor(
                // 本文のページとみなされる (句読点のある文の) 本文にする (`ReadingTests` の本文と同じ形)
                pageTextsByImageWidth: [8: "一枚目の本文です。続きを、読む。", 9: "二枚目の本文です。続きを、読む。", 10: "二枚目の本文です。続きを、読む。"]
            ),
            modelContext: modelContext,
            currentDateTime: { Date() },
            recordExcludedScreen: { _ in },
            pauseAfterEachImage: .zero,
            recordCapturedImage: { recordedImageWidths.append($0.width) },
            keepPageImage: { _ in },
            save: {}
        )
        #expect(recordedImageWidths == [8, 9, 10])
        #expect(readingSession.capturedPages.count == 2)
    }
}

/// フィードバックのファイル (`makeFeedback`・`writeFeedbackFile`) の中身を確かめる。
@MainActor struct FeedbackFileTests {
    /// テストごとの、ファイルを置くディレクトリ。名前の空白は、空白のあるパスで動くことを確かめるため。
    private let workingDirectoryURL = URL.temporaryDirectory.appending(path: "Feedback File Tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// フィードバックの中身に、本文 (取り込んだ順)・問いの全部 (作った順)・答えと判定・押した問いの位置・メモ・版・OS・指示の文の候補が入ることを確かめる。
    @Test func フィードバックに読書と問いの中身が入る() throws {
        let readingSession = makeAnsweredReadingSession()
        let judgementPromptCandidate = try #require(JudgementPromptCandidate.allCases.last)
        #expect(
            makeFeedback(
                readingSession: readingSession,
                // 見つからない時は nil になり、押した問いの位置の比べで落ちる
                pressedQuestion: readingSession.questions.first { $0.text == "2 つ目の問い" },
                memo: "  選択肢が本文に無い\n",
                promptCandidates: (question: .readableQuestion, judgement: judgementPromptCandidate),
                createdDateTime: Date(timeIntervalSince1970: 2_000_000),
                bundleInfo: ["CFBundleShortVersionString": "1.2.0", "CFBundleVersion": "45"],
                osVersion: "iOS 27.1"
            )
                == Feedback(
                    createdDateTime: Date(timeIntervalSince1970: 2_000_000),
                    memo: "選択肢が本文に無い",
                    appVersion: "1.2.0",
                    buildNumber: "45",
                    osVersion: "iOS 27.1",
                    questionPromptCandidate: QuestionPromptCandidate.readableQuestion.rawValue,
                    judgementPromptCandidate: judgementPromptCandidate.rawValue,
                    bookTitle: "見本の本",
                    questionKinds: ["comprehension", "written"],
                    questionGuidance: "用語を問う",
                    readingStartedDateTime: Date(timeIntervalSince1970: 1_000_000),
                    readingEndedDateTime: Date(timeIntervalSince1970: 1_000_600),
                    pressedQuestionIndex: 1,
                    previousReadingPageTexts: [],
                    pages: [
                        FeedbackPage(capturedDateTime: Date(timeIntervalSince1970: 1_000_010), text: "1 ページ目の本文"),
                        FeedbackPage(capturedDateTime: Date(timeIntervalSince1970: 1_000_020), text: "2 ページ目の本文"),
                    ],
                    questions: [
                        FeedbackQuestion(
                            kind: "comprehension",
                            text: "1 つ目の問い",
                            choices: ["ア", "イ", "ウ", "エ"],
                            modelAnswer: "ア",
                            evidenceQuote: "1 ページ目",
                            answers: [
                                FeedbackAnswer(answeredDateTime: Date(timeIntervalSince1970: 1_000_700), text: "イ", isCorrect: false),
                                FeedbackAnswer(answeredDateTime: Date(timeIntervalSince1970: 1_000_710), text: "ア", isCorrect: true),
                            ]
                        ),
                        FeedbackQuestion(
                            kind: "written",
                            text: "2 つ目の問い",
                            choices: [],
                            modelAnswer: "本文の要点",
                            evidenceQuote: "2 ページ目",
                            answers: []
                        ),
                    ]
                )
        )
    }

    /// 問いを選ばずに押した時 (履歴の読書の画面) は、押した問いの位置を書かないことを確かめる。
    @Test func 問いを選ばずに押すと押した問いの位置は無い() {
        #expect(
            makeFeedback(
                readingSession: makeAnsweredReadingSession(),
                pressedQuestion: nil,
                memo: "",
                promptCandidates: (question: .original, judgement: releasedJudgementPromptCandidate),
                createdDateTime: Date(),
                bundleInfo: [:],
                osVersion: "iOS 27.1"
            ).pressedQuestionIndex == nil
        )
    }

    /// 同じ本の、この読書より前に始めた読書の本文だけが、読んだ順に入ることを確かめる (後の読書と、ほかの本の読書は入らない)。
    @Test func 前の読書の本文が入る() throws {
        let modelContext = ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        let books = ["読んだ本", "ほかの本"].map { Book(id: UUID(), createdDateTime: Date(), title: $0, questionKinds: [.written], questionGuidance: nil) }
        // (本の位置, 始めた日時の秒, ページの本文)。並べ替えを確かめるため、読んだ順と違う順で足す。
        let readingSessions = [(0, 200.0, "2 回目"), (0, 100.0, "1 回目"), (0, 300.0, "送る読書"), (0, 400.0, "後の読書"), (1, 100.0, "ほかの本の読書")].map { bookIndex, startedSeconds, pageText in
            let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(timeIntervalSince1970: startedSeconds), endedDateTime: nil, book: books[bookIndex])
            modelContext.insert(readingSession)
            modelContext.insert(CapturedPage(id: UUID(), capturedDateTime: readingSession.startedDateTime, text: pageText, readingSession: readingSession))
            return readingSession
        }
        try modelContext.save()
        let feedback = makeFeedback(
            readingSession: readingSessions[2],
            pressedQuestion: nil,
            memo: "",
            promptCandidates: (question: .original, judgement: releasedJudgementPromptCandidate),
            createdDateTime: Date(),
            bundleInfo: [:],
            osVersion: "iOS 27.1"
        )
        #expect(feedback.previousReadingPageTexts == ["1 回目", "2 回目"])
        #expect(feedback.pages.map(\.text) == ["送る読書"])
    }

    /// 作ったファイルが zip で、展開すると JSON と動画が 1 つのディレクトリに入っていて、JSON を読み戻すと同じ中身になることを確かめる。
    /// 何度作っても、最後に作った中身の zip が 1 つだけ残ることも確かめる。
    @Test func ファイルはJSONと動画を入れたzipになる() throws {
        let feedback = makeFeedback(
            readingSession: makeAnsweredReadingSession(),
            pressedQuestion: nil,
            memo: "メモ",
            promptCandidates: (question: .original, judgement: releasedJudgementPromptCandidate),
            createdDateTime: Date(timeIntervalSince1970: 2_000_000),
            bundleInfo: [:],
            osVersion: "iOS 27.1"
        )
        try FileManager.default.createDirectory(at: workingDirectoryURL, withIntermediateDirectories: true)
        let videoURL = workingDirectoryURL.appending(path: "source.mp4")
        try Data("video".utf8).write(to: videoURL)
        _ = try writeFeedbackFile(feedback: feedback, videoURL: nil, workingDirectoryURL: workingDirectoryURL, directoryName: "doquiz-feedback-test")
        let zipURL = try writeFeedbackFile(feedback: feedback, videoURL: videoURL, workingDirectoryURL: workingDirectoryURL, directoryName: "doquiz-feedback-test")
        #expect(zipURL.lastPathComponent == "doquiz-feedback-test.zip")
        #expect(
            Set(try FileManager.default.contentsOfDirectory(atPath: workingDirectoryURL.path(percentEncoded: false))) == ["source.mp4", "doquiz-feedback-test.zip"]
        )
        let entries = try zipEntries(zipData: try Data(contentsOf: zipURL))
        #expect(Set(entries.keys) == ["doquiz-feedback-test/\(feedbackJSONFileName)", "doquiz-feedback-test/\(feedbackVideoFileName)"])
        #expect(try decodeFeedback(data: try #require(entries["doquiz-feedback-test/\(feedbackJSONFileName)"])) == feedback)
        #expect(entries["doquiz-feedback-test/\(feedbackVideoFileName)"] == Data("video".utf8))
    }

    /// 動画が無い時は、zip に JSON だけが入ることを確かめる。
    @Test func 動画が無い時はJSONだけのzipになる() throws {
        #expect(
            Set(
                try zipEntries(
                    zipData: try Data(
                        contentsOf: try writeFeedbackFile(
                            feedback: makeFeedback(
                                readingSession: makeAnsweredReadingSession(),
                                pressedQuestion: nil,
                                memo: "",
                                promptCandidates: (question: .original, judgement: releasedJudgementPromptCandidate),
                                createdDateTime: Date(),
                                bundleInfo: [:],
                                osVersion: "iOS 27.1"
                            ),
                            videoURL: nil,
                            workingDirectoryURL: workingDirectoryURL,
                            directoryName: "doquiz-feedback-no-video"
                        ))
                ).keys) == ["doquiz-feedback-no-video/\(feedbackJSONFileName)"])
    }

    /// 入れる動画を読めない時は、zip を返さずに error を投げることを確かめる。
    @Test func 動画を読めない時はファイルを作らない() {
        #expect(throws: (any Error).self) {
            try writeFeedbackFile(
                feedback: makeFeedback(
                    readingSession: makeAnsweredReadingSession(),
                    pressedQuestion: nil,
                    memo: "",
                    promptCandidates: (question: .original, judgement: releasedJudgementPromptCandidate),
                    createdDateTime: Date(),
                    bundleInfo: [:],
                    osVersion: "iOS 27.1"
                ),
                videoURL: workingDirectoryURL.appending(path: "no-such.mp4"),
                workingDirectoryURL: workingDirectoryURL,
                directoryName: "doquiz-feedback-no-such-video"
            )
        }
        #expect(!FileManager.default.fileExists(atPath: workingDirectoryURL.appending(path: "doquiz-feedback-no-such-video.zip").path(percentEncoded: false)))
    }

    /// 前に作ったフィードバックの zip と、途中で失敗して残ったディレクトリだけが消え、ほかのファイルが残ることを確かめる。何度呼んでも、ディレクトリが無くても失敗しない。
    @Test func 前に送ったフィードバックのファイルだけが消える() throws {
        deleteSharedFeedbackFiles(workingDirectoryURL: workingDirectoryURL)
        try FileManager.default.createDirectory(
            at: workingDirectoryURL.appending(path: feedbackDirectoryName(createdDateTime: Date(timeIntervalSince1970: 1_000_000))),
            withIntermediateDirectories: true
        )
        for fileName in ["\(feedbackDirectoryName(createdDateTime: Date(timeIntervalSince1970: 2_000_000))).zip", "doquiz-other.zip"] {
            try Data("file".utf8).write(to: workingDirectoryURL.appending(path: fileName))
        }
        for _ in 1...2 {
            deleteSharedFeedbackFiles(workingDirectoryURL: workingDirectoryURL)
            #expect(try FileManager.default.contentsOfDirectory(atPath: workingDirectoryURL.path(percentEncoded: false)) == ["doquiz-other.zip"])
        }
    }

    /// フィードバックのディレクトリの名前に、作った日時が秒まで入ることを確かめる。
    @Test func ディレクトリの名前に作った日時が入る() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        #expect(
            feedbackDirectoryName(
                createdDateTime: try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9, minute: 5, second: 7)))
            ) == "doquiz-feedback-20261213-090507"
        )
    }

    /// 本・2 ページ・2 つの問い (1 つ目に 2 回の答え) のある、終えた読書の記録を作る。並べ替えを確かめるため、ページと問いと答えは逆の順で足す。
    private func makeAnsweredReadingSession() -> ReadingSession {
        let readingSession = ReadingSession(
            id: UUID(),
            startedDateTime: Date(timeIntervalSince1970: 1_000_000),
            endedDateTime: Date(timeIntervalSince1970: 1_000_600),
            book: Book(id: UUID(), createdDateTime: Date(), title: "見本の本", questionKinds: [.comprehension, .written], questionGuidance: "用語を問う")
        )
        readingSession.capturedPages = [
            CapturedPage(id: UUID(), capturedDateTime: Date(timeIntervalSince1970: 1_000_020), text: "2 ページ目の本文", readingSession: nil),
            CapturedPage(id: UUID(), capturedDateTime: Date(timeIntervalSince1970: 1_000_010), text: "1 ページ目の本文", readingSession: nil),
        ]
        let firstQuestion = Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_000_600),
            kind: .comprehension,
            text: "1 つ目の問い",
            choices: ["ア", "イ", "ウ", "エ"],
            modelAnswer: "ア",
            evidenceQuote: "1 ページ目",
            readingSession: nil
        )
        firstQuestion.answers = [
            Answer(id: UUID(), answeredDateTime: Date(timeIntervalSince1970: 1_000_710), text: "ア", isCorrect: true, question: nil),
            Answer(id: UUID(), answeredDateTime: Date(timeIntervalSince1970: 1_000_700), text: "イ", isCorrect: false, question: nil),
        ]
        readingSession.questions = [
            Question(
                id: UUID(),
                createdDateTime: Date(timeIntervalSince1970: 1_000_601),
                kind: .written,
                text: "2 つ目の問い",
                choices: [],
                modelAnswer: "本文の要点",
                evidenceQuote: "2 ページ目",
                readingSession: nil
            ),
            firstQuestion,
        ]
        return readingSession
    }
}

/// 画像の幅ごとに決めた本文を返す、偽の `PageTextExtractor`。本文を決めていない幅の画像では空の本文を返す。
private nonisolated struct WidthPageTextExtractor: PageTextExtractor {
    /// 画像の幅と、その画像から抽出されたことにする本文。
    let pageTextsByImageWidth: [Int: String]

    /// `image` の幅に決めた本文を返す。
    func extractPageText(image: CGImage) async throws -> String {
        pageTextsByImageWidth[image.width] ?? ""
    }
}

/// 1 色で塗った `width` × `height` の画像を作る。
private func makeSolidColorImage(width: Int, height: Int, color: (red: Double, green: Double, blue: Double)) throws -> CGImage {
    guard
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        throw FeedbackVideoRecordingError(description: "画像を作れませんでした")
    }
    context.setFillColor(CGColor(red: color.red, green: color.green, blue: color.blue, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    guard let image = context.makeImage() else {
        throw FeedbackVideoRecordingError(description: "画像を作れませんでした")
    }
    return image
}

/// 2 つの色 `lhs`・`rhs` の、赤・緑・青の差の 2 乗の和を返す。
private func colorDistance(lhs: (red: Double, green: Double, blue: Double), rhs: (red: Double, green: Double, blue: Double)) -> Double {
    pow(lhs.red - rhs.red, 2) + pow(lhs.green - rhs.green, 2) + pow(lhs.blue - rhs.blue, 2)
}

/// `image` の中央の 1 画素の色を、0 から 1 の値で返す。
private func centerColor(image: CGImage) throws -> (red: Double, green: Double, blue: Double) {
    try pixelColor(image: image, x: image.width / 2, y: image.height / 2)
}

/// `image` の左下から `x`・`y` 画素目の 1 画素の色を、0 から 1 の値で返す。
private func pixelColor(image: CGImage, x: Int, y: Int) throws -> (red: Double, green: Double, blue: Double) {
    var pixel = [UInt8](repeating: 0, count: 4)
    guard
        let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else {
        throw FeedbackVideoRecordingError(description: "色を読めませんでした")
    }
    context.draw(image, in: CGRect(x: -Double(x), y: -Double(y), width: Double(image.width), height: Double(image.height)))
    return (red: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255, blue: Double(pixel[2]) / 255)
}

/// zip のデータ `zipData` の中のファイルを、zip の中のパスから中身への対応にして返す。ディレクトリの項目は入れない。
///
/// `NSFileCoordinator` の `forUploading` が作る zip が、展開しない (STORE) か deflate で書くかは文書に無いため、両方を読む。
/// deflate は Apple の Compression (`COMPRESSION_ZLIB` は raw deflate) で展開する。
private func zipEntries(zipData: Data) throws -> [String: Data] {
    let bytes = [UInt8](zipData)
    /// `offset` から 2 バイトの little endian の値。
    func uint16(offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
    /// `offset` から 4 バイトの little endian の値。
    func uint32(offset: Int) -> Int { uint16(offset: offset) | uint16(offset: offset + 2) << 16 }
    // 中央ディレクトリの終わりの記録 (0x06054b50) を後ろから探す。
    guard let endOffset = stride(from: bytes.count - 22, through: 0, by: -1).first(where: { uint32(offset: $0) == 0x0605_4b50 }) else {
        throw FeedbackVideoRecordingError(description: "zip の終わりの記録がありません")
    }
    var entries: [String: Data] = [:]
    var centralOffset = uint32(offset: endOffset + 16)
    for _ in 0..<uint16(offset: endOffset + 10) {
        guard uint32(offset: centralOffset) == 0x0201_4b50 else {
            throw FeedbackVideoRecordingError(description: "zip の中央ディレクトリを読めません")
        }
        let method = uint16(offset: centralOffset + 10)
        let nameLength = uint16(offset: centralOffset + 28)
        let localOffset = uint32(offset: centralOffset + 42)
        let name = String(decoding: bytes[(centralOffset + 46)..<(centralOffset + 46 + nameLength)], as: UTF8.self)
        let dataOffset = localOffset + 30 + uint16(offset: localOffset + 26) + uint16(offset: localOffset + 28)
        // 中央ディレクトリの項目の 20 バイト目から圧縮後の大きさ、24 バイト目から展開後の大きさ、30・32 バイト目から拡張の欄とコメントの長さ (zip の形式の決まり)
        let compressed = Data(bytes[dataOffset..<(dataOffset + uint32(offset: centralOffset + 20))])
        if !name.hasSuffix("/") {
            switch method {
            case 0:
                entries[name] = compressed
            case 8:
                entries[name] = try inflate(compressed: compressed, uncompressedSize: uint32(offset: centralOffset + 24))
            default:
                throw FeedbackVideoRecordingError(description: "zip の圧縮の方法 \(method) を読めません")
            }
        }
        centralOffset += 46 + nameLength + uint16(offset: centralOffset + 30) + uint16(offset: centralOffset + 32)
    }
    return entries
}

/// raw deflate のデータ `compressed` を展開し、`uncompressedSize` バイトのデータにして返す。
private func inflate(compressed: Data, uncompressedSize: Int) throws -> Data {
    guard uncompressedSize > 0 else {
        return Data()
    }
    var output = [UInt8](repeating: 0, count: uncompressedSize)
    guard
        compressed.withUnsafeBytes({ source in
            compression_decode_buffer(
                &output,
                uncompressedSize,
                source.bindMemory(to: UInt8.self).baseAddress!,
                compressed.count,
                nil,
                COMPRESSION_ZLIB
            )
        }) == uncompressedSize
    else {
        throw FeedbackVideoRecordingError(description: "zip の中身を展開できません")
    }
    return Data(output)
}
