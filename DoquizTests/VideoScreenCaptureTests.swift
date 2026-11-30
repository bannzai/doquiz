import AVFoundation
import CoreGraphics
import Foundation
import Testing

@testable import Doquiz

/// `VideoScreenCapture` が、動画から決まった間隔ごとの画面を流し、動画の終わりと `stop()` で流れを error なしで終えることを、見本の録画で確かめる。
@MainActor struct VideoScreenCaptureTests {
    /// 見本の横書きの録画のファイル。
    private let videoURL: URL

    /// 見本の横書きの録画を `DoquizTests/SampleReadingRecordings/` から読む。
    init() throws {
        videoURL = try sampleReadingRecordingURL(writingDirection: .horizontal)
    }

    /// 1 秒ごとに取り出すと、動画の長さの秒数を切り上げた枚数 (0 秒・1 秒・… の、動画の長さより前の時点の数) と、最後のフレームの 1 枚の画面が、
    /// 録画の大きさで届いて終わることを確かめる。
    @Test func 動画の長さに合わせた枚数の画面が届いて終わる() async throws {
        let durationSeconds = try await AVURLAsset(url: videoURL).load(.duration).seconds
        // 画面の画像を溜めず (1 枚 10MB を超えるため)、枚数と大きさだけを数える。
        var imageSizes: [CGSize] = []
        for try await image in try await VideoScreenCapture(videoURL: videoURL, frameInterval: .seconds(1)).start() {
            imageSizes.append(CGSize(width: image.width, height: image.height))
        }
        #expect(imageSizes.count == Int(durationSeconds.rounded(.up)) + 1)
        // 録画した端末の iPhone 17 の画面の画素数 (1206 × 2622)。
        #expect(imageSizes.allSatisfy { $0 == CGSize(width: 1206, height: 2622) })
    }

    /// 1 枚目を受け取った後に `stop()` を呼ぶと、残りの画面を渡さずに流れが error なしで終わることを確かめる。
    @Test func 止めると残りの画面を渡さずに終わる() async throws {
        let videoScreenCapture = VideoScreenCapture(videoURL: videoURL, frameInterval: .seconds(1))
        var imageCount = 0
        for try await _ in try await videoScreenCapture.start() {
            imageCount += 1
            videoScreenCapture.stop()
        }
        #expect(imageCount == 1)
    }

    /// 存在しないファイルを渡すと、`start()` が error を投げることを確かめる。
    @Test func 読めない動画では始められない() async {
        await #expect(throws: (any Error).self) {
            _ = try await VideoScreenCapture(videoURL: URL(filePath: "/nonexistent/sample-reading.mp4"), frameInterval: .seconds(1)).start()
        }
    }
}
