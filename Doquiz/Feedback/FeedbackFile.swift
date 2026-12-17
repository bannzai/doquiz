import Foundation
import UIKit

/// 読書の記録 `readingSession` から、フィードバックの中身を作って返す。
///
/// - Parameters:
///   - readingSession: フィードバックを送る読書の記録。ページと問いと回答を読む
///   - pressedQuestion: ボタンを押した時に出していた問い。問いを選ばずに押した時は nil。`Feedback.pressedQuestionIndex` に、`Feedback.questions` の中の位置で書く
///   - memo: owner が書いたメモ。前後の空白と改行を除いて入れる
///   - promptCandidates: ボタンを押した時に、このビルドが使う指示の文の候補 (`promptCandidateSelection`)
///   - createdDateTime: ファイルを作った日時
///   - bundleInfo: アプリの Info.plist の値 (版とビルドの番号を読む)。読めない値は空にする
///   - osVersion: OS の版
func makeFeedback(
    readingSession: ReadingSession,
    pressedQuestion: Question?,
    memo: String,
    promptCandidates: (question: QuestionPromptCandidate, judgement: JudgementPromptCandidate),
    createdDateTime: Date,
    bundleInfo: [String: Any],
    osVersion: String
) -> Feedback {
    Feedback(
        createdDateTime: createdDateTime,
        memo: memo.trimmingCharacters(in: .whitespacesAndNewlines),
        // 版とビルド番号はアプリの Info.plist に必ずあり、無いのはテストの bundle だけのため、空で表す
        appVersion: bundleInfo["CFBundleShortVersionString"] as? String ?? "",
        buildNumber: bundleInfo["CFBundleVersion"] as? String ?? "",
        osVersion: osVersion,
        questionPromptCandidate: promptCandidates.question.rawValue,
        judgementPromptCandidate: promptCandidates.judgement.rawValue,
        // 本を消した後の読書の記録は本を持たないため、本の名前を空で表す (Mac の報告にも空のまま出す)
        bookTitle: readingSession.book?.title ?? "",
        questionKinds: (readingSession.book?.questionKinds ?? []).map(\.rawValue),
        questionGuidance: readingSession.book?.questionGuidance,
        readingStartedDateTime: readingSession.startedDateTime,
        readingEndedDateTime: readingSession.endedDateTime,
        pressedQuestionIndex: pressedQuestion.flatMap { pressedQuestion in
            feedbackSortedQuestions(readingSession: readingSession).firstIndex { $0.id == pressedQuestion.id }
        },
        // 本を消した後の読書の記録は、同じ本の前の読書を辿れないため空にする
        previousReadingPageTexts: readingSession.book.map { previousReadingPageTexts(book: $0, readingSession: readingSession) } ?? [],
        pages: readingSession.capturedPages
            .sorted { $0.capturedDateTime < $1.capturedDateTime }
            .map { FeedbackPage(capturedDateTime: $0.capturedDateTime, text: $0.text) },
        questions: feedbackSortedQuestions(readingSession: readingSession).map { question in
            FeedbackQuestion(
                kind: question.kind.rawValue,
                text: question.text,
                choices: question.choices,
                modelAnswer: question.modelAnswer,
                evidenceQuote: question.evidenceQuote,
                answers: question.answers
                    .sorted { $0.answeredDateTime < $1.answeredDateTime }
                    .map { FeedbackAnswer(answeredDateTime: $0.answeredDateTime, text: $0.text, isCorrect: $0.isCorrect) }
            )
        }
    )
}

/// `readingSession` の問いを、フィードバックに書く順 (作った順) に並べて返す。`Feedback.questions` と `Feedback.pressedQuestionIndex` はこの並び。
func feedbackSortedQuestions(readingSession: ReadingSession) -> [Question] {
    readingSession.questions.sorted { $0.createdDateTime < $1.createdDateTime }
}

/// フィードバックのファイル (zip) を作り、その URL を返す。
///
/// `workingDirectoryURL` の下に、フィードバックの中身の JSON (`feedbackJSONFileName`) と、`videoURL` がある時はその動画 (`feedbackVideoFileName`) を
/// 入れたディレクトリを作り、zip にして `workingDirectoryURL` に置く。zip の中は、ディレクトリ (`directoryName`) の下に 2 つのファイルが入る形
/// (Mac の `ditto -x -k` で展開すると同じディレクトリができる)。
/// 前に作った同じ名前のディレクトリと zip は消して作り直す (何度呼んでも、最後に呼んだ中身の zip が 1 つ残る)。
/// zip にするのは、iOS に zip を作る API が無く、`NSFileCoordinator` の `forUploading` がディレクトリを zip にするため
/// (出典: https://developer.apple.com/documentation/foundation/nsfilecoordinator/readingoptions/foruploading )。
/// - Throws: ディレクトリ・ファイル・zip を書けなかった時
func writeFeedbackFile(feedback: Feedback, videoURL: URL?, workingDirectoryURL: URL, directoryName: String) throws -> URL {
    let directoryURL = workingDirectoryURL.appending(path: directoryName, directoryHint: .isDirectory)
    let zipURL = workingDirectoryURL.appending(path: "\(directoryName).zip")
    for existingURL in [directoryURL, zipURL] where FileManager.default.fileExists(atPath: existingURL.path(percentEncoded: false)) {
        try FileManager.default.removeItem(at: existingURL)
    }
    try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    try feedbackJSON(feedback: feedback).write(to: directoryURL.appending(path: feedbackJSONFileName))
    if let videoURL {
        try FileManager.default.copyItem(at: videoURL, to: directoryURL.appending(path: feedbackVideoFileName))
    }
    var coordinationError: NSError?
    var copyError: (any Error)?
    NSFileCoordinator().coordinate(readingItemAt: directoryURL, options: .forUploading, error: &coordinationError) { temporaryZipURL in
        // 渡された zip は、この処理を抜けると消されるため、この中で置き場へ移す (上の出典の「the system deletes it after the block returns」)。
        do {
            try FileManager.default.moveItem(at: temporaryZipURL, to: zipURL)
        } catch {
            copyError = error
        }
    }
    try FileManager.default.removeItem(at: directoryURL)
    if let error = coordinationError ?? copyError {
        throw error
    }
    return zipURL
}

/// フィードバックのファイルのディレクトリと zip の名前の先頭。一時ディレクトリの中で、消すもの (`deleteSharedFeedbackFiles`) を見分けるのにも使う。
private let feedbackDirectoryNamePrefix = "doquiz-feedback-"

/// `workingDirectoryURL` の直下に残っている、前に作ったフィードバックのファイル (`writeFeedbackFile` の zip と、途中で失敗して残ったディレクトリ) を全部消す。
/// 動画の写しが入っているため、次のファイルを作る前・アプリを開いた時・フィードバックの機能を OFF にした時に呼ぶ。
/// 共有シートを閉じた時に呼ばないのは、閉じた後も送り先がファイルを読んでいることがあるかを確かめていないため。
/// 消せなかったファイルは残し、次に呼んだ時にまた消す。
func deleteSharedFeedbackFiles(workingDirectoryURL: URL) {
    for fileURL in (try? FileManager.default.contentsOfDirectory(at: workingDirectoryURL, includingPropertiesForKeys: nil)) ?? []
    where fileURL.lastPathComponent.hasPrefix(feedbackDirectoryNamePrefix) {
        try? FileManager.default.removeItem(at: fileURL)
    }
}

/// フィードバックのファイルのディレクトリの名前。作った日時 `createdDateTime` を入れ、Mac で受け取ったファイルが重ならないようにする。
func feedbackDirectoryName(createdDateTime: Date) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = .current
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    return "\(feedbackDirectoryNamePrefix)\(formatter.string(from: createdDateTime))"
}

/// 端末の OS の版 (例: `iOS 27.1`)。
var deviceOSVersion: String {
    "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
}
