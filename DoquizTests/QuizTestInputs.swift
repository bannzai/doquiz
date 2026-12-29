import CoreGraphics
import Foundation
import Testing

@testable import Doquiz

/// 判定のテストで使う記述の問い。模範の答えは「記憶に残りやすい」。読むたびに別の問いを作る。
var writtenQuestion: Question {
    Question(
        id: UUID(),
        createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
        kind: .written,
        text: "中断した作業はどうなるか。",
        choices: [],
        modelAnswer: "記憶に残りやすい",
        evidenceQuote: "中断した作業は記憶に残りやすい。",
        readingSession: nil
    )
}

/// 幅 `width`・高さ 1 の画像を新しく作る。どの画面の画像かを幅で見分けるため、中身は決めない。作るたびに別の画像になる。
/// 既定の幅 1 は、どの画面の画像かを見分けないテストで使う最小の大きさ。
nonisolated func makeImage(width: Int = 1) throws -> CGImage {
    try #require(
        CGContext(
            data: nil,
            width: width,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage()
    )
}
