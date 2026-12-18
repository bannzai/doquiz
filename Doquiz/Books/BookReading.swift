import Foundation
import Observation

/// 本の画面で続いている読書の状態と、読書を始める・終える操作。本の画面 (`BookView`) が 1 つ持つ。
///
/// 本の画面の外に置くのは、「読書を始める」と「読書を終える」が重なった時に 2 回目を無視することと、
/// 終える時に読書の記録を保存できなかった時の後始末を、画面を通さずに単体テストで確かめるため (https://github.com/bannzai/doquiz/issues/60 )。
@Observable
final class BookReading {
    /// 取り込みを始めている途中か (画面共有の選択画面を出している間など)。
    private(set) var isStartingReading = false
    /// 読書を終えている途中か。
    private(set) var isFinishingReading = false
    /// 続いている読書の記録か、クイズを出している読書の記録。読書中でもクイズ中でもなければ nil。
    /// nil でない間、本の画面は読書中の画面かクイズの画面を上に出す。クイズを終えた時に本の画面が nil にする。
    var readingSession: ReadingSession?
    /// 上に出す画面を、読書中の画面からクイズの画面に切り替えたか。「読書を終える」で読書を終えられた時に true にし、次の読書を始める時に false に戻す
    /// (クイズを終えた時に戻すと、閉じている途中の画面が読書中の画面に変わって見えるため)。
    var isShowingQuiz = false
    /// 続いている読書の取り込み。読書中でなければ nil。
    private(set) var screenCapture: (any ScreenCapture)?
    /// 続いている読書の、ページを足す処理を動かしているタスク。読書中でなければ nil。
    private(set) var pageSaving: Task<Void, any Error>?
    /// 続いている読書の画面を動画に残す書き手。フィードバックの動画を残さない読書と、読書中でない時は nil。
    private(set) var feedbackVideoRecorder: FeedbackVideoRecorder?
    /// 読書を始められなかった時・途中で止まった時・終える時に保存できなかった時の案内。案内することが無ければ nil。
    /// 無料の回数を使い切った後に購入した時は、本の画面が nil にする。
    var readingGuide: String?

    /// 読書を始める。取り込みが始まったら読書中の画面を出し、ページを足す処理が error で終わった時 (取り込みが途中で止まった時) は読書を終える。
    ///
    /// 始めている途中にもう一度呼ばれた時は何もせず nil を返す (始まった取り込みを止める画面が無くなるのを防ぐため)。
    /// 始められなかった時は、読書の状態を変えずに案内を出し、`handleStartFailure` を呼ぶ。
    /// - Parameters:
    ///   - start: 取り込みを始め、読書の記録・取り込み・ページを足す処理・動画の書き手を返す操作。始められなかった時は error を投げる
    ///   - handleStartFailure: 始められなかった時に、案内を出した後で呼ぶ操作 (本の画面は、無料の回数を使い切った時に購入の画面を出す)
    ///   - save: 途中で止まって読書を終える時の、保存先への書き込み (`finishReading` に渡す)
    /// - Returns: 始める処理を動かしているタスク。ページを足す処理が終わるまで (途中で止まった時は読書を終えるまで) 続く。何もしなかった時は nil
    @discardableResult
    func beginReading(
        start:
            @escaping () async throws -> (
                readingSession: ReadingSession,
                screenCapture: any ScreenCapture,
                pageSaving: Task<Void, any Error>,
                feedbackVideoRecorder: FeedbackVideoRecorder?
            ),
        handleStartFailure: @escaping (any Error) -> Void,
        save: @escaping () throws -> Void
    ) -> Task<Void, Never>? {
        guard !isStartingReading else {
            return nil
        }
        isStartingReading = true
        readingGuide = nil
        return Task {
            do {
                let startedReading = try await start()
                screenCapture = startedReading.screenCapture
                pageSaving = startedReading.pageSaving
                feedbackVideoRecorder = startedReading.feedbackVideoRecorder
                isShowingQuiz = false
                readingSession = startedReading.readingSession
                isStartingReading = false
                do {
                    try await startedReading.pageSaving.value
                } catch {
                    await finishReading(save: save)
                }
            } catch {
                readingGuide = readingStartFailureGuide(error: error)
                isStartingReading = false
                handleStartFailure(error)
            }
        }
    }

    /// 続いている読書を終えて、読書中の画面をクイズの画面に切り替える。読書中でなければ何もしない。
    ///
    /// 取り込みが途中で止まっていた時は、クイズを出さずに読書中の画面を閉じて (`readingSession` を nil にして)、その案内を出す。
    /// 読書の記録を保存できなかった時も、クイズを出さずに読書中の画面を閉じて、エラーの内容を出す
    /// (取り込みは既に止まっていて、読書中の画面の「取り込み中」が事実と違う表示になるため)。
    /// 終えている途中にもう一度呼ばれた時は何もしない (後から終わった方が、先の保存の失敗の案内を消さないようにするため)。
    /// - Parameter save: 保存先への書き込み (アプリは `modelContext.save` を渡す。保存の失敗をテストで起こせるよう引数にしている)
    func finishReading(save: () throws -> Void) async {
        guard !isFinishingReading, let readingSession, let screenCapture, let pageSaving else {
            return
        }
        isFinishingReading = true
        defer { isFinishingReading = false }
        do {
            readingGuide = readingEndGuide(
                pageSavingError: try await endReading(
                    readingSession: readingSession,
                    screenCapture: screenCapture,
                    pageSaving: pageSaving,
                    currentDateTime: { Date() },
                    save: save
                )
            )
        } catch {
            readingGuide = readingEndSaveFailureGuide(error: error)
        }
        self.screenCapture = nil
        self.pageSaving = nil
        // 取り込みを止めた後に書き終える (止めるまでに届いた画面を動画に入れるため)。
        await feedbackVideoRecorder?.finish(finishedDateTime: Date())
        feedbackVideoRecorder = nil
        if readingGuide == nil {
            isShowingQuiz = true
        } else {
            self.readingSession = nil
        }
    }
}
