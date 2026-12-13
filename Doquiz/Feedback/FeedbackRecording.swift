import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import SwiftUI

/// 開発者メニューで、フィードバックの機能を ON にしているかを保存する、UserDefaults のキー。
let feedbackEnabledKey = "feedbackEnabled"

/// 読書中に取り込んだ画面を、フィードバックのために動画に残すか。
///
/// フィードバックの機能が ON (`isFeedbackEnabled`) で、開発者メニューを出す配り方 (開発用のビルドか TestFlight) の時だけ残す。
/// App Store で配ったビルドでは、ON を保存した端末 (TestFlight のビルドで ON にした後に App Store のビルドを入れた端末) でも残さない
/// (取り込んだ画像を保存しない決まりの例外は、開発者メニューで ON にした間だけ。`documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)。
func recordsFeedbackVideo(isFeedbackEnabled: Bool, appDistribution: AppDistribution) -> Bool {
    isFeedbackEnabled && showsDeveloperMenu(appDistribution: appDistribution)
}

/// フィードバックの動画を残しておく読書の数。新しい読書の動画を作り始める時に、始めた日時が新しい順にこの数より後の読書の動画を消す。
///
/// 3 にした理由: おかしな問いは読書を終えた直後のクイズか、その後に履歴で見つけることが多く、直前の数回の読書の動画があれば送れる。
/// 1 回の読書の動画は数 MB から数十 MB で (30 分ほど読んだ時の大きさは実機で計測していない)、3 本なら端末の容量を使い続けない
/// (担当 (agent) が決めた。`documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)。
let feedbackRecordingKeptReadingSessionCount = 3

/// アプリが使う、フィードバックの動画を置くディレクトリ。Application Support の下に置き、iCloud のバックアップから外す。
///
/// Application Support にしたのは、iOS が定期的に消す Caches と tmp に置くと、送る前の動画が消えうるため。
/// バックアップから外す印 (`isExcludedFromBackup`) は、中のファイルをまとめて外せるディレクトリに付ける (`prepareFeedbackRecordingsDirectory`)。
/// どちらも Apple の文書による (「The system periodically purges these directories」「To indicate the system can exclude a group of related files from iCloud Backup,
/// move those files into a directory and update the directory's isExcludedFromBackup resource value.」
/// https://developer.apple.com/documentation/foundation/optimizing-your-app-s-data-for-icloud-backup )。
/// 同じ文書は、この印がシステムへの目安で、バックアップに入らないことの保証ではないとも書いている。
nonisolated let appFeedbackRecordingsDirectoryURL = URL.applicationSupportDirectory.appending(path: "FeedbackRecordings", directoryHint: .isDirectory)

/// UI テストの起動 (メモリ内の保存先の起動) と単体テストの起動で使う、フィードバックの動画を置くディレクトリ。起動ごとに別のディレクトリにする
/// (保存データと同じく、UI テストの起動が前の起動の動画を読まず、端末の Application Support に触れないため)。
func makeTestLaunchFeedbackRecordingsDirectoryURL() -> URL {
    // 名前に空白を入れるのは、アプリの置き場 (`Application Support`) と同じく、空白のあるパスで動画を探せることをテストで確かめるため。
    URL.temporaryDirectory.appending(path: "Feedback Recordings-\(UUID().uuidString)", directoryHint: .isDirectory)
}

extension EnvironmentValues {
    /// フィードバックの動画を置くディレクトリ。アプリの入口 (`DoquizApp`) が決めて渡す。
    /// 既定をアプリのディレクトリにしているのは、Preview と、入口を通らない画面でもアプリと同じ場所を読むため。
    @Entry var feedbackRecordingsDirectoryURL = appFeedbackRecordingsDirectoryURL
}

/// `directoryURL` に置く、読書の記録 `readingSessionID` の書き終えた動画のファイルの URL を返す。ファイルがあるかは確かめない。
func feedbackRecordingFileURL(directoryURL: URL, readingSessionID: UUID) -> URL {
    directoryURL.appending(path: "\(readingSessionID.uuidString).mp4")
}

/// 動画のファイル `fileURL` を書いている途中の置き場の URL を返す。書き終えた時に `fileURL` へ移す。
///
/// 分けるのは、読書中にアプリが終了して書き終えられなかった動画 (読めない) を、書き終えた動画として送らないため。
/// 残った途中のファイルは、名前が読書の記録の ID でないため、次の起動か次の読書で消える (`feedbackRecordingFileURLsToDelete`)。
func feedbackRecordingWritingFileURL(fileURL: URL) -> URL {
    fileURL.deletingLastPathComponent().appending(path: "writing-\(fileURL.lastPathComponent)")
}

/// `directoryURL` を作り、iCloud のバックアップから外す印を付ける。既にある時も印を付け直す (何度呼んでも同じ状態になる)。
func prepareFeedbackRecordingsDirectory(directoryURL: URL) throws {
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    var resourceValues = URLResourceValues()
    resourceValues.isExcludedFromBackup = true
    var mutableDirectoryURL = directoryURL
    try mutableDirectoryURL.setResourceValues(resourceValues)
}

/// `directoryURL` にある動画のファイル (書いている途中のものを含む) の URL を返す。ディレクトリが無い時は空を返す。
func feedbackRecordingFileURLs(directoryURL: URL) -> [URL] {
    ((try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.pathExtension == "mp4" }
}

/// `directoryURL` にある動画のファイル `recordingFileURLs` のうち、消すものを返す。
///
/// 残すのは、読書の記録 `readingSessions` のうち始めた日時が新しい順に `keptReadingSessionCount` 件の読書の動画だけ。
/// 消した読書の記録 (`readingSessions` に無い読書) の動画と、名前が読書の記録の ID でないファイル (書き終えられなかった動画) も消す。
func feedbackRecordingFileURLsToDelete(directoryURL: URL, recordingFileURLs: [URL], readingSessions: [ReadingSession], keptReadingSessionCount: Int) -> [URL] {
    let keptFileNames = Set(
        readingSessions
            .sorted { $0.startedDateTime > $1.startedDateTime }
            .prefix(keptReadingSessionCount)
            .map { feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: $0.id).lastPathComponent }
    )
    return recordingFileURLs.filter { !keptFileNames.contains($0.lastPathComponent) }
}

/// `directoryURL` の動画のうち、`feedbackRecordingFileURLsToDelete` が返すものを消す。消せなかったファイルは残し、次に呼んだ時にまた消す。
/// `readingSessions` は保存済みの読書の記録全部で、読み出せなかった時は nil。nil の時は、残す読書が分からないため何も消さない。
func deleteOldFeedbackRecordings(directoryURL: URL, readingSessions: [ReadingSession]?) {
    guard let readingSessions else {
        return
    }
    for fileURL in feedbackRecordingFileURLsToDelete(
        directoryURL: directoryURL,
        recordingFileURLs: feedbackRecordingFileURLs(directoryURL: directoryURL),
        readingSessions: readingSessions,
        keptReadingSessionCount: feedbackRecordingKeptReadingSessionCount
    ) {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// `directoryURL` の動画を全部消す。消せなかったファイルは残し、次に呼んだ時にまた消す。
func deleteAllFeedbackRecordings(directoryURL: URL) {
    for fileURL in feedbackRecordingFileURLs(directoryURL: directoryURL) {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// `directoryURL` の動画のうち、残さないものを消す。フィードバックの機能が OFF の時と、App Store で配ったビルドと分かった時は全部を、
/// ほかの時は `deleteOldFeedbackRecordings` で古い動画を消す。アプリを開いて配り方を見分けた後に呼ぶ。
///
/// `appDistribution` は `loadAppDistribution` の結果。見分けられなかった時 (nil) は全部を消さない (TestFlight のビルドを通信できない所で開いただけで、送る前の動画が消えないため)。
/// `readingSessions` は `deleteOldFeedbackRecordings` に渡す。
func deleteFeedbackRecordingsNotKept(isFeedbackEnabled: Bool, appDistribution: AppDistribution?, directoryURL: URL, readingSessions: [ReadingSession]?) {
    if !isFeedbackEnabled || appDistribution == .appStore {
        deleteAllFeedbackRecordings(directoryURL: directoryURL)
    } else {
        deleteOldFeedbackRecordings(directoryURL: directoryURL, readingSessions: readingSessions)
    }
}

/// 開発者メニューでフィードバックの機能を OFF にした時に、`recordingsDirectoryURL` の動画と、`workingDirectoryURL` に残っている送るために作ったファイルを全部消す。
func deleteAllFeedbackFiles(recordingsDirectoryURL: URL, workingDirectoryURL: URL) {
    deleteAllFeedbackRecordings(directoryURL: recordingsDirectoryURL)
    deleteSharedFeedbackFiles(workingDirectoryURL: workingDirectoryURL)
}

/// アプリを起動した時に、残さないフィードバックのファイルを消し、画面で使う配り方を返す。
///
/// 前に送ったファイル (`workingDirectoryURL`) は、起動した時には共有シートが読んでいないため、配り方を問わず先に消す。動画 (`recordingsDirectoryURL`) は、
/// `loadAppDistribution` で配り方を見分けた後に `deleteFeedbackRecordingsNotKept` で消す。`readingSessions` は見分けた後に呼び、保存済みの読書の記録全部を返す (読み出せなかった時は nil)。
/// 配り方を見分けられなかった時に `.appStore` を返すのは、開発者メニューとフィードバックを出さない側に倒すため。
func prepareFeedbackAtLaunch(
    isFeedbackEnabled: Bool,
    recordingsDirectoryURL: URL,
    workingDirectoryURL: URL,
    readingSessions: () -> [ReadingSession]?,
    loadAppDistribution: () async -> AppDistribution?
) async -> AppDistribution {
    deleteSharedFeedbackFiles(workingDirectoryURL: workingDirectoryURL)
    let appDistribution = await loadAppDistribution()
    deleteFeedbackRecordingsNotKept(
        isFeedbackEnabled: isFeedbackEnabled,
        appDistribution: appDistribution,
        directoryURL: recordingsDirectoryURL,
        readingSessions: readingSessions()
    )
    return appDistribution ?? .appStore
}

/// 読書中の画面に、動画を端末に残している案内を出すか。`feedbackVideoRecorder` は、動画を残さない読書では nil。
/// 書くのに失敗した後は動画が残らないため、案内を出さない。
func showsFeedbackRecordingNotice(feedbackVideoRecorder: FeedbackVideoRecorder?) -> Bool {
    feedbackVideoRecorder?.hasFailed == false
}

/// 読書の記録 `readingSession` の動画を作り始める。先に `directoryURL` の古い動画を消し (`deleteOldFeedbackRecordings`)、動画を書く `FeedbackVideoRecorder` を返す。
/// 動画を残さない時 (`recordsFeedbackVideo` が false) と、`readingSessions` が nil の時は、何もせずに nil を返す。
/// `readingSession` が動画を残す直近の読書に入らない時 (端末の時計が前に戻り、前の読書より古い日時で始まった時) は、古い動画を消した後に nil を返す。
///
/// `readingSessions` は、`readingSession` を含めた保存済みの読書の記録全部。読み出せなかった時は nil で、古い動画を消せないまま動画を足すと残す数を超えるため、動画を作らない。
func startFeedbackVideoRecording(
    isFeedbackEnabled: Bool,
    appDistribution: AppDistribution,
    readingSession: ReadingSession,
    readingSessions: [ReadingSession]?,
    directoryURL: URL
) -> FeedbackVideoRecorder? {
    guard recordsFeedbackVideo(isFeedbackEnabled: isFeedbackEnabled, appDistribution: appDistribution), let readingSessions else {
        return nil
    }
    deleteOldFeedbackRecordings(directoryURL: directoryURL, readingSessions: readingSessions)
    let fileURL = feedbackRecordingFileURL(directoryURL: directoryURL, readingSessionID: readingSession.id)
    guard
        feedbackRecordingFileURLsToDelete(
            directoryURL: directoryURL,
            recordingFileURLs: [fileURL],
            readingSessions: readingSessions,
            keptReadingSessionCount: feedbackRecordingKeptReadingSessionCount
        ).isEmpty
    else {
        return nil
    }
    return FeedbackVideoRecorder(directoryURL: directoryURL, fileURL: fileURL)
}

/// 画像の大きさ `imageWidth` × `imageHeight` から、動画の画面の大きさを返す。縦横それぞれを偶数に切り上げ、64 より小さければ 64 にする。
///
/// 偶数にするのは、H.264 の色の情報が縦横 2 画素ごとの 4:2:0 で、奇数の大きさを符号化できないため。
/// 64 を下限にするのは、開発者メニューの偽の取り込みの画像が 1 × 1 で、符号化器が受け付ける最小の大きさが文書に無いため、
/// H.264 の符号化の単位 (16 × 16 画素) より十分に大きい値にした (1 × 1 の画像を書いて読み戻せることは単体テストで確かめる)。
func feedbackVideoCanvasSize(imageWidth: Int, imageHeight: Int) -> (width: Int, height: Int) {
    (width: max(64, imageWidth + imageWidth % 2), height: max(64, imageHeight + imageHeight % 2))
}

/// 読書中に取り込んだ画面を、1 つの動画のファイル (H.264 の mp4) に書く。開発者メニューでフィードバックを ON にした読書だけで使う。
///
/// 画面の大きさは最初の画像で決め (`feedbackVideoCanvasSize`)、後の画像は縦横の比を保って画面に収め、余りを黒で埋める (端末を回して大きさが変わった時のため)。
/// 画像は取り込んだ日時の間隔のまま並べる (Mac で `VideoScreenCapture` が同じ間隔で画面を取り出し、端末と近い画面の並びにするため)。
/// 書いている間は途中の置き場 (`feedbackRecordingWritingFileURL`) に書き、`finish` で書き終えた動画だけを `fileURL` に置く。
/// 書けなかった時は、途中のファイルを消して、その後の画像を書かない (動画の失敗で読書を止めないため、error を投げない)。読書中の画面は `hasFailed` を読んで案内を変える。
/// 冪等ではない: 画像を渡すたびに動画にフレームが 1 つ増える。
@Observable final class FeedbackVideoRecorder {
    /// 動画のファイルを置くディレクトリ。最初の画像を書く時に作る。
    private let directoryURL: URL
    /// 書き終えた動画を置くファイル。
    let fileURL: URL
    /// 動画を書く AVFoundation の書き手。最初の画像を書く時に作る。
    private var assetWriter: AVAssetWriter?
    /// 動画のフレームを受け取る入力。
    private var assetWriterInput: AVAssetWriterInput?
    /// 画面の画素を入力に渡す adaptor。
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    /// 動画の画面の大きさ。最初の画像で決める。
    private var canvasSize: (width: Int, height: Int)?
    /// 最初の画像を取り込んだ日時。動画の 0 秒にする。
    private var firstCapturedDateTime: Date?
    /// 最後に書いたフレームの、動画の始めからの時刻。
    private var lastPresentationTime: CMTime?
    /// 書くのに失敗したか。失敗した後は画像を書かず、動画は残らない。
    private(set) var hasFailed = false

    /// - Parameters:
    ///   - directoryURL: 動画のファイルを置くディレクトリ (`prepareFeedbackRecordingsDirectory` で作る)
    ///   - fileURL: 書き終えた動画を置くファイル。既にある時は、書き終えた時に置き換える
    init(directoryURL: URL, fileURL: URL) {
        self.directoryURL = directoryURL
        self.fileURL = fileURL
    }

    /// 画像 `image` を、取り込んだ日時 `capturedDateTime` のフレームとして書く。
    ///
    /// 前に書いたフレームより後の日時でない画像と、書き手が次のフレームを受け取れない間に届いた画像は書かない (動画の時刻は増え続ける必要があるため)。
    func append(image: CGImage, capturedDateTime: Date) {
        guard !hasFailed else {
            return
        }
        do {
            try appendThrowing(image: image, capturedDateTime: capturedDateTime)
        } catch {
            hasFailed = true
            assetWriter?.cancelWriting()
            assetWriter = nil
            assetWriterInput = nil
            pixelBufferAdaptor = nil
            try? FileManager.default.removeItem(at: feedbackRecordingWritingFileURL(fileURL: fileURL))
        }
    }

    /// `append` の中身。書けなかった時は error を投げる。
    private func appendThrowing(image: CGImage, capturedDateTime: Date) throws {
        if assetWriter == nil {
            try startWriting(image: image, capturedDateTime: capturedDateTime)
        }
        guard
            let assetWriter, let assetWriterInput, let pixelBufferAdaptor, let canvasSize, let firstCapturedDateTime,
            let pixelBufferPool = pixelBufferAdaptor.pixelBufferPool
        else {
            throw FeedbackVideoRecordingError(description: "動画の書き手を用意できませんでした")
        }
        // 書き手が途中で失敗した時 (端末の空きが無い等) は、下の isReadyForMoreMediaData が false のままになり、待っているだけの時と区別できないため、先に確かめる。
        guard assetWriter.status == .writing else {
            throw assetWriter.error ?? FeedbackVideoRecordingError(description: "動画を書く途中で失敗しました")
        }
        // 600 は動画で広く使う時刻の単位 (1 秒の 600 分の 1)。取り込みの間隔 (1 秒ほど) より十分に細かい。
        let presentationTime = CMTime(seconds: capturedDateTime.timeIntervalSince(firstCapturedDateTime), preferredTimescale: 600)
        if let lastPresentationTime, CMTimeCompare(presentationTime, lastPresentationTime) <= 0 {
            return
        }
        guard assetWriterInput.isReadyForMoreMediaData else {
            return
        }
        var pixelBuffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pixelBufferPool, &pixelBuffer) == kCVReturnSuccess, let pixelBuffer else {
            throw FeedbackVideoRecordingError(description: "動画のフレームを用意できませんでした")
        }
        try drawFeedbackVideoFrame(image: image, pixelBuffer: pixelBuffer, canvasSize: canvasSize)
        guard pixelBufferAdaptor.append(pixelBuffer, withPresentationTime: presentationTime) else {
            throw assetWriter.error ?? FeedbackVideoRecordingError(description: "動画のフレームを書けませんでした")
        }
        lastPresentationTime = presentationTime
    }

    /// 最初の画像 `image` の大きさで動画の書き手を作り、書き始める。
    private func startWriting(image: CGImage, capturedDateTime: Date) throws {
        try prepareFeedbackRecordingsDirectory(directoryURL: directoryURL)
        let writingFileURL = feedbackRecordingWritingFileURL(fileURL: fileURL)
        // AVAssetWriter は既にあるファイルに書けないため、同じ読書の途中のファイルが残っていれば消す。
        if FileManager.default.fileExists(atPath: writingFileURL.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: writingFileURL)
        }
        let canvasSize = feedbackVideoCanvasSize(imageWidth: image.width, imageHeight: image.height)
        let assetWriter = try AVAssetWriter(outputURL: writingFileURL, fileType: .mp4)
        let assetWriterInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: canvasSize.width,
                AVVideoHeightKey: canvasSize.height,
            ]
        )
        // 取り込みの画像は待たずに次が届くため、書き手が受け取れない間の画像は捨てる (溜めると読書の間メモリが増えるため)。
        assetWriterInput.expectsMediaDataInRealTime = true
        guard assetWriter.canAdd(assetWriterInput) else {
            throw FeedbackVideoRecordingError(description: "動画の入力を足せませんでした")
        }
        assetWriter.add(assetWriterInput)
        let pixelBufferAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: assetWriterInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: canvasSize.width,
                kCVPixelBufferHeightKey as String: canvasSize.height,
            ]
        )
        guard assetWriter.startWriting() else {
            throw assetWriter.error ?? FeedbackVideoRecordingError(description: "動画を書き始められませんでした")
        }
        assetWriter.startSession(atSourceTime: .zero)
        self.assetWriter = assetWriter
        self.assetWriterInput = assetWriterInput
        self.pixelBufferAdaptor = pixelBufferAdaptor
        self.canvasSize = canvasSize
        firstCapturedDateTime = capturedDateTime
    }

    /// 動画を書き終える。最後のフレームは、読書を終えた日時 `finishedDateTime` まで出ている長さにする。
    ///
    /// 書き終えた動画を `fileURL` に置く。書くのに失敗した時は、動画を残さない (Mac で読めない動画を送らないため)。2 回目以降の呼び出しは何もしない。
    func finish(finishedDateTime: Date) async {
        guard let assetWriter, let assetWriterInput else {
            return
        }
        self.assetWriter = nil
        self.assetWriterInput = nil
        pixelBufferAdaptor = nil
        // 途中のファイルは、書き終えて `fileURL` へ移した後には無く、ほかの時は残さない。
        defer { try? FileManager.default.removeItem(at: feedbackRecordingWritingFileURL(fileURL: fileURL)) }
        guard let lastPresentationTime, let firstCapturedDateTime, assetWriter.status == .writing else {
            assetWriter.cancelWriting()
            return
        }
        assetWriterInput.markAsFinished()
        assetWriter.endSession(
            atSourceTime: CMTimeMaximum(
                lastPresentationTime,
                CMTime(seconds: finishedDateTime.timeIntervalSince(firstCapturedDateTime), preferredTimescale: 600)
            )
        )
        await withCheckedContinuation { continuation in
            assetWriter.finishWriting {
                continuation.resume()
            }
        }
        guard assetWriter.status == .completed else {
            return
        }
        // 移せなかった時は動画が残らず、フィードバックのボタンは動画が無い時の案内を出す (動画の失敗で読書を止めないため)。
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.moveItem(at: feedbackRecordingWritingFileURL(fileURL: fileURL), to: fileURL)
    }
}

/// フィードバックの動画を書けなかったことを表す error。
nonisolated struct FeedbackVideoRecordingError: Error, CustomStringConvertible {
    /// 書けなかった理由。
    let description: String
}

/// `image` を、縦横の比を保って `canvasSize` の画面の中央に収め、余りを黒で埋めて `pixelBuffer` (32BGRA) に描く。
func drawFeedbackVideoFrame(image: CGImage, pixelBuffer: CVPixelBuffer, canvasSize: (width: Int, height: Int)) throws {
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
    guard
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(pixelBuffer),
            width: canvasSize.width,
            height: canvasSize.height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
    else {
        throw FeedbackVideoRecordingError(description: "動画のフレームに描けませんでした")
    }
    context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: canvasSize.width, height: canvasSize.height))
    let scale = min(Double(canvasSize.width) / Double(image.width), Double(canvasSize.height) / Double(image.height))
    let drawnWidth = Double(image.width) * scale
    let drawnHeight = Double(image.height) * scale
    context.draw(
        image,
        in: CGRect(
            x: (Double(canvasSize.width) - drawnWidth) / 2,
            y: (Double(canvasSize.height) - drawnHeight) / 2,
            width: drawnWidth,
            height: drawnHeight
        )
    )
}
