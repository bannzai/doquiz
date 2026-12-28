import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import Doquiz

/// 起動の環境変数で渡した画面の画像を流す取り込みのテスト。
struct ScreenImagesScreenCaptureTests {
    /// 空の一時ディレクトリを作って返す。
    private func makeDirectory() throws -> URL {
        let directoryURL = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    /// 幅が `width` で高さが 1 の PNG を `fileURL` に書く。
    private func writePNG(width: Int, fileURL: URL) throws {
        let destination = try #require(CGImageDestinationCreateWithURL(fileURL as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(
            destination,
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
            ),
            nil
        )
        #expect(CGImageDestinationFinalize(destination))
    }

    /// 配るビルドと同じく環境変数が無い起動では、実物の取り込みが使われる。
    @Test func 環境変数が無い時は取り込みを作らない() {
        #expect(makeScreenImagesScreenCapture(environment: [:]) == nil)
    }

    /// PNG でないファイルは飛ばし、PNG はファイル名の昇順に流し、止めると終わる。
    @Test func 画像のPNGだけをファイル名の順に流す() async throws {
        let directoryURL = try makeDirectory()
        // 作った順と名前の順を変えて、名前の順に並ぶことを確かめる
        try writePNG(width: 3, fileURL: directoryURL.appending(path: "page-03.png"))
        try writePNG(width: 1, fileURL: directoryURL.appending(path: "page-01.png"))
        try writePNG(width: 2, fileURL: directoryURL.appending(path: "page-02.png"))
        try Data("memo".utf8).write(to: directoryURL.appending(path: "memo.txt"))

        let screenCapture = try #require(makeScreenImagesScreenCapture(environment: [screenImagesDirectoryEnvironmentKey: directoryURL.path(percentEncoded: false)]))
        var iterator = try await screenCapture.start().makeAsyncIterator()
        var widths: [Int] = []
        for _ in 0..<3 {
            widths.append(try #require(try await iterator.next()).width)
        }
        await screenCapture.stop()
        #expect(widths == [1, 2, 3])
        #expect(try await iterator.next() == nil)
    }

    /// PNG が 1 枚も無いディレクトリでは、始められるが画像は流れず、止めると終わる。
    @Test func 画像のPNGが無いディレクトリでは画像を流さずに終わる() async throws {
        let directoryURL = try makeDirectory()
        try Data("memo".utf8).write(to: directoryURL.appending(path: "memo.txt"))
        let screenCapture = try #require(makeScreenImagesScreenCapture(environment: [screenImagesDirectoryEnvironmentKey: directoryURL.path(percentEncoded: false)]))
        var iterator = try await screenCapture.start().makeAsyncIterator()
        await screenCapture.stop()
        #expect(try await iterator.next() == nil)
    }

    /// 壊れた PNG を黙って飛ばすと画面が欠けたまま読書が進むため、始める時に止める。
    @Test func 画像として読めないPNGがある時は始める時にerrorを投げる() async throws {
        let directoryURL = try makeDirectory()
        try Data("broken".utf8).write(to: directoryURL.appending(path: "page-01.png"))
        let screenCapture = try #require(makeScreenImagesScreenCapture(environment: [screenImagesDirectoryEnvironmentKey: directoryURL.path(percentEncoded: false)]))
        await #expect(throws: UnreadableScreenImageError(fileName: "page-01.png")) {
            _ = try await screenCapture.start()
        }
    }

    /// 環境変数のパスの書き間違いは、画像が 0 枚の読書にせず、始める時に止める。
    @Test func ディレクトリが無い時は始める時にerrorを投げる() async throws {
        let screenCapture = try #require(
            makeScreenImagesScreenCapture(
                environment: [screenImagesDirectoryEnvironmentKey: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path(percentEncoded: false)]
            )
        )
        await #expect(throws: CocoaError.self) {
            _ = try await screenCapture.start()
        }
    }
}
