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

    @Test func 環境変数が無い時は取り込みを作らない() {
        #expect(makeScreenImagesScreenCapture(environment: [:]) == nil)
    }

    @Test func 画像のPNGだけをファイル名の順に流す() async throws {
        let directoryURL = try makeDirectory()
        // 作った順と名前の順を変えて、名前の順に並ぶことを確かめる
        try writePNG(width: 3, fileURL: directoryURL.appending(path: "page-03.png"))
        try writePNG(width: 1, fileURL: directoryURL.appending(path: "page-01.png"))
        try writePNG(width: 2, fileURL: directoryURL.appending(path: "page-02.png"))
        try Data("memo".utf8).write(to: directoryURL.appending(path: "memo.txt"))

        let screenCapture = try #require(makeScreenImagesScreenCapture(environment: [screenImagesDirectoryEnvironmentKey: directoryURL.path()]))
        var iterator = try await screenCapture.start().makeAsyncIterator()
        var widths: [Int] = []
        for _ in 0..<3 {
            widths.append(try #require(try await iterator.next()).width)
        }
        await screenCapture.stop()
        #expect(widths == [1, 2, 3])
        #expect(try await iterator.next() == nil)
    }

    @Test func 画像として読めないPNGがある時は始める時にerrorを投げる() async throws {
        let directoryURL = try makeDirectory()
        try Data("broken".utf8).write(to: directoryURL.appending(path: "page-01.png"))
        let screenCapture = try #require(makeScreenImagesScreenCapture(environment: [screenImagesDirectoryEnvironmentKey: directoryURL.path()]))
        await #expect(throws: UnreadableScreenImageError(fileName: "page-01.png")) {
            _ = try await screenCapture.start()
        }
    }

    @Test func ディレクトリが無い時は始める時にerrorを投げる() async throws {
        let screenCapture = try #require(
            makeScreenImagesScreenCapture(
                environment: [screenImagesDirectoryEnvironmentKey: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).path()]
            )
        )
        await #expect(throws: CocoaError.self) {
            _ = try await screenCapture.start()
        }
    }
}
