import Foundation
import SwiftData
import Testing

@testable import Doquiz

/// 本の画面の読書の状態 (`BookReading`) が、「読書を始める」と「読書を終える」が重なった時に 2 回目を無視することと、
/// 始められなかった時・途中で止まった時・終える時に保存できなかった時の後始末を、偽の取り込みとメモリ内の保存先で確かめる。
@MainActor
struct BookReadingTests {
    /// 読書の記録を属させる本。
    private let book: Book
    /// 本と読書の記録を入れる、端末に書き込まない保存先の context。
    private let modelContext: ModelContext

    /// テストごとに、メモリ内の保存先を新しく作り、本を 1 冊入れる。
    init() throws {
        modelContext = ModelContext(try makeModelContainer(isStoredInMemoryOnly: true))
        book = Book(id: UUID(), createdDateTime: Date(timeIntervalSince1970: 0), title: "潮見町の灯台日誌", questionKinds: QuestionKind.allCases, questionGuidance: nil)
        modelContext.insert(book)
        try modelContext.save()
    }

    /// テストが保存に起こさせる失敗。
    private struct SaveFailure: Error {}

    /// 偽の取り込みに起こさせる、途中で止まる失敗。
    private struct CaptureInterruption: Error {}

    /// 1 回目の呼び出しだけ `SaveFailure` を投げ、2 回目からは何もしない保存。呼ばれた回数を数える。
    private final class FailingOnceSave {
        /// 呼ばれた回数。
        private(set) var callCount = 0

        /// 1 回目だけ `SaveFailure` を投げる。
        func save() throws {
            callCount += 1
            if callCount == 1 {
                throw SaveFailure()
            }
        }
    }

    /// `condition` が成り立つまで、ほかのタスクに順番を譲りながら待つ。
    /// テストが制限時間で取り消された時は `CancellationError` を投げる (成り立たない不具合で、テストが終わらなくなるのを防ぐ)。
    private func waitUntil(condition: () -> Bool) async throws {
        while !condition() {
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    /// `screenCapture` で取り込みを始め、読書の記録を作り、取り込んだ画像を受け取り切るまで動くページを足す処理と合わせて返す操作を作る。
    /// 画像は受け取るだけで保存しない (ページを足す処理の中身は `ReadingTests` が確かめている)。
    private func makeStart(screenCapture: FakeScreenCapture) -> () async throws -> (
        readingSession: ReadingSession,
        screenCapture: any ScreenCapture,
        pageSaving: Task<Void, any Error>,
        feedbackVideoRecorder: FeedbackVideoRecorder?
    ) {
        {
            let capturedImages = try await screenCapture.start()
            let readingSession = ReadingSession(id: UUID(), startedDateTime: Date(timeIntervalSince1970: 60), endedDateTime: nil, book: book)
            modelContext.insert(readingSession)
            return (
                readingSession: readingSession,
                screenCapture: screenCapture,
                pageSaving: Task {
                    for try await _ in capturedImages {}
                },
                feedbackVideoRecorder: nil
            )
        }
    }

    /// 画像を 1 枚も流さず、止めるまで続く偽の取り込みで読書を始め、読書中の画面が出る (`readingSession` が入る) まで待つ。
    /// - Returns: 始める処理を動かしているタスク
    private func beginReadingUntilStarted(bookReading: BookReading) async throws -> Task<Void, Never> {
        let beginning = try #require(
            bookReading.beginReading(
                start: makeStart(screenCapture: FakeScreenCapture(images: [], startError: nil, interruptionError: nil)),
                handleStartFailure: { _ in },
                save: {}
            )
        )
        try await waitUntil { bookReading.readingSession != nil }
        return beginning
    }

    /// 始める処理を呼んだ直後から始めている途中になり、取り込みが始まると始めている途中が終わって読書中の画面 (読書の記録) が出ることを確かめる。
    @Test(.timeLimit(.minutes(1))) func 始めると呼んだ時点で始めている途中になり始まると読書中の画面に切り替わる() async throws {
        let bookReading = BookReading()
        let beginning = bookReading.beginReading(
            start: makeStart(screenCapture: FakeScreenCapture(images: [], startError: nil, interruptionError: nil)),
            handleStartFailure: { _ in },
            save: {}
        )

        // 呼んだ時点で (取り込みを始める前に)、本の画面が戻るボタンを隠し「読書を始める」を押せなくするための値が入る。
        #expect(bookReading.isStartingReading)
        try await waitUntil { bookReading.readingSession != nil }
        #expect(!bookReading.isStartingReading)
        #expect(!bookReading.isShowingQuiz)
        #expect(bookReading.screenCapture != nil)
        #expect(bookReading.pageSaving != nil)
        #expect(bookReading.readingGuide == nil)

        await bookReading.finishReading(save: {})
        await beginning?.value
    }

    /// 始めている途中の 2 回目の呼び出しが nil を返し、取り込みを始める処理と読書の記録が 1 つずつにとどまることを確かめる。
    @Test(.timeLimit(.minutes(1))) func 始めている途中にもう一度呼ぶと何もせず取り込みは1回だけ始まる() async throws {
        let bookReading = BookReading()
        let (startGate, openStartGate) = AsyncStream<Void>.makeStream()
        var startCallCount = 0
        let start = makeStart(screenCapture: FakeScreenCapture(images: [], startError: nil, interruptionError: nil))
        let beginning = bookReading.beginReading(
            start: {
                startCallCount += 1
                // 1 回目が取り込みを始め終える前に 2 回目を呼ぶため、テストが開けるまで待つ。
                for await _ in startGate {}
                return try await start()
            },
            handleStartFailure: { _ in },
            save: {}
        )
        try await waitUntil { startCallCount == 1 }

        #expect(
            bookReading.beginReading(
                start: {
                    startCallCount += 1
                    return try await start()
                },
                handleStartFailure: { _ in },
                save: {}
            ) == nil
        )
        openStartGate.finish()
        try await waitUntil { bookReading.readingSession != nil }
        #expect(startCallCount == 1)
        #expect(try modelContext.fetch(FetchDescriptor<ReadingSession>()).count == 1)

        await bookReading.finishReading(save: {})
        await beginning?.value
    }

    /// 取り込みを始められなかった時に、読書中の画面を出さず、始められなかった案内を出し、失敗を 1 回だけ呼び出し側に渡すことを確かめる。
    @Test(.timeLimit(.minutes(1))) func 取り込みを始められない時は読書中の画面を出さず案内を出して失敗を知らせる() async throws {
        let bookReading = BookReading()
        var handledErrors: [any Error] = []
        await bookReading.beginReading(
            start: makeStart(screenCapture: FakeScreenCapture(images: [], startError: ScreenCaptureStartError.unavailable, interruptionError: nil)),
            handleStartFailure: { handledErrors.append($0) },
            save: {}
        )?.value

        #expect(!bookReading.isStartingReading)
        #expect(bookReading.readingSession == nil)
        #expect(bookReading.screenCapture == nil)
        #expect(bookReading.readingGuide == "この iPhone では画面の取り込みを使えないため 読書を始められません")
        #expect(handledErrors.count == 1)
        #expect(handledErrors.first as? ScreenCaptureStartError == .unavailable)
    }

    /// 始められなかった時の案内が、次の読書を始めた時に消えることを確かめる。
    @Test(.timeLimit(.minutes(1))) func 前の案内は次の読書を始めると消える() async throws {
        let bookReading = BookReading()
        await bookReading.beginReading(
            start: makeStart(screenCapture: FakeScreenCapture(images: [], startError: ScreenCaptureStartError.unavailable, interruptionError: nil)),
            handleStartFailure: { _ in },
            save: {}
        )?.value
        #expect(bookReading.readingGuide != nil)

        let beginning = try await beginReadingUntilStarted(bookReading: bookReading)

        #expect(bookReading.readingGuide == nil)
        await bookReading.finishReading(save: {})
        await beginning.value
    }

    /// 読書を終えて保存できた時に、記録を 1 回保存して終えた日時を入れ、同じ読書の記録のままクイズの画面に切り替えることを確かめる。
    @Test(.timeLimit(.minutes(1))) func 終えて保存できるとクイズの画面に切り替わる() async throws {
        let bookReading = BookReading()
        let beginning = try await beginReadingUntilStarted(bookReading: bookReading)
        let readingSession = try #require(bookReading.readingSession)
        var saveCallCount = 0

        await bookReading.finishReading(save: { saveCallCount += 1 })
        await beginning.value

        #expect(saveCallCount == 1)
        #expect(readingSession.endedDateTime != nil)
        #expect(bookReading.isShowingQuiz)
        #expect(bookReading.readingSession === readingSession)
        #expect(bookReading.readingGuide == nil)
        #expect(bookReading.screenCapture == nil)
        #expect(bookReading.pageSaving == nil)
        #expect(!bookReading.isFinishingReading)
    }

    /// 読書を終える時に保存できなかった時に、クイズを出さずに読書中の画面を閉じ、保存できなかった案内を出すことを確かめる。
    @Test(.timeLimit(.minutes(1))) func 終える時に保存できないと読書中の画面を閉じて保存できなかった案内を出す() async throws {
        let bookReading = BookReading()
        let beginning = try await beginReadingUntilStarted(bookReading: bookReading)

        await bookReading.finishReading(save: { throw SaveFailure() })
        await beginning.value

        #expect(bookReading.readingSession == nil)
        #expect(!bookReading.isShowingQuiz)
        #expect(bookReading.readingGuide?.hasPrefix("読書の記録を保存できませんでした\n") == true)
        #expect(bookReading.screenCapture == nil)
        #expect(bookReading.pageSaving == nil)
        #expect(!bookReading.isFinishingReading)
    }

    /// 終えている途中の 2 回目の呼び出しが保存を呼ばず、先の呼び出しの保存の失敗の案内を消さないことを確かめる。
    @Test(.timeLimit(.minutes(1))) func 終えている途中にもう一度呼ぶと何もせず先の保存の失敗の案内が残る() async throws {
        let bookReading = BookReading()
        let beginning = try await beginReadingUntilStarted(bookReading: bookReading)
        let failingOnceSave = FailingOnceSave()
        let firstFinishing = Task {
            await bookReading.finishReading(save: failingOnceSave.save)
        }
        // 1 回目が、ページを足す処理の終わりを待っている間 (保存の前) に 2 回目を呼ぶ。
        try await waitUntil { bookReading.isFinishingReading }

        await bookReading.finishReading(save: failingOnceSave.save)
        await firstFinishing.value
        await beginning.value

        #expect(failingOnceSave.callCount == 1)
        #expect(bookReading.readingSession == nil)
        #expect(!bookReading.isShowingQuiz)
        #expect(bookReading.readingGuide?.hasPrefix("読書の記録を保存できませんでした\n") == true)
    }

    /// 取り込みが途中で止まった時に、読書を終えて記録を保存し、クイズを出さずに途中で止まった案内を出すことを確かめる。
    @Test(.timeLimit(.minutes(1))) func 取り込みが途中で止まると読書を終えて途中で止まった案内を出す() async throws {
        let bookReading = BookReading()
        var saveCallCount = 0
        await bookReading.beginReading(
            start: makeStart(screenCapture: FakeScreenCapture(images: [], startError: nil, interruptionError: CaptureInterruption())),
            handleStartFailure: { _ in },
            save: { saveCallCount += 1 }
        )?.value

        #expect(saveCallCount == 1)
        #expect(bookReading.readingSession == nil)
        #expect(!bookReading.isShowingQuiz)
        #expect(bookReading.readingGuide == "取り込みが途中で止まったため 読書を終えました\n止まるまでに読んだページの本文は残っています")
        #expect(try modelContext.fetch(FetchDescriptor<ReadingSession>()).first?.endedDateTime != nil)
    }

    /// 読書中でない時に終える処理を呼んでも、保存も案内もクイズへの切り替えも起きないことを確かめる。
    @Test(.timeLimit(.minutes(1))) func 読書中でない時に終えると何もしない() async {
        let bookReading = BookReading()
        var saveCallCount = 0

        await bookReading.finishReading(save: { saveCallCount += 1 })

        #expect(saveCallCount == 0)
        #expect(bookReading.readingGuide == nil)
        #expect(!bookReading.isShowingQuiz)
    }
}
