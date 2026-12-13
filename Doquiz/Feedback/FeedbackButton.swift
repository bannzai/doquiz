import SwiftUI
import UIKit

/// フィードバックのボタン。開発者メニューでフィードバックの機能を ON にしていて、開発者メニューを出す配り方 (開発用のビルドか TestFlight) の時だけ出す。
///
/// 押すと、メモ (任意の 1 行) を書く確認を出し、「ファイルを作って送る」で読書の記録 `readingSession` のフィードバックのファイル (`writeFeedbackFile`) を作って共有シートを開く。
/// 読書中の動画 (`feedbackRecordingFileURL`) がある時は、ファイルに入れる。
struct FeedbackButton: View {
    /// フィードバックを送る読書の記録。
    let readingSession: ReadingSession
    /// 画面に今出している問い。問いを選ばずに押す画面と、問いを出していない時は nil。
    let displayedQuestion: Question?
    /// 開発者メニューで、フィードバックの機能を ON にしているか。
    /// 既定を false にしているのは、ON にしていない端末で読書中の画面を動画に残さないため (`documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)。
    @AppStorage(feedbackEnabledKey) private var isFeedbackEnabled = false
    /// このアプリの配り方。
    @Environment(\.appDistribution) private var appDistribution
    /// フィードバックの動画を置くディレクトリ。
    @Environment(\.feedbackRecordingsDirectoryURL) private var feedbackRecordingsDirectoryURL
    /// メモを書く確認を出しているか。
    @State private var isWritingMemo = false
    /// ボタンを押した時に出していた問い。メモを書いている間に画面の問いが変わっても (問いを作り終えた時等)、押した時の問いで送るために持つ。
    @State private var pressedQuestion: Question?
    /// owner が書いているメモ。
    @State private var memo = ""
    /// 共有シートで送る、作ったフィードバックのファイル。共有シートを出していない時は nil。
    @State private var sharedFeedbackFile: SharedFeedbackFile?
    /// ファイルを作れなかった時の案内。失敗していなければ nil。
    @State private var failureGuide: String?
    #if DEBUG
        /// 開発者メニューで選んだ、問いを作る指示の文の候補。選んでいない時は nil。
        @AppStorage(developerMenuQuestionPromptCandidateKey) private var storedQuestionPromptCandidate: QuestionPromptCandidate?
        /// 開発者メニューで選んだ、答えを判定する指示の文の候補。選んでいない時は nil。
        @AppStorage(developerMenuJudgementPromptCandidateKey) private var storedJudgementPromptCandidate: JudgementPromptCandidate?
    #endif

    var body: some View {
        if recordsFeedbackVideo(isFeedbackEnabled: isFeedbackEnabled, appDistribution: appDistribution) {
            Button {
                memo = ""
                pressedQuestion = displayedQuestion
                isWritingMemo = true
            } label: {
                Label {
                    Text(verbatim: "フィードバック")
                } icon: {
                    Image(systemName: "exclamationmark.bubble")
                }
                .font(.caption.bold())
            }
            .accessibilityIdentifier("feedback_button")
            .alert(Text(verbatim: "フィードバックを送る"), isPresented: $isWritingMemo) {
                TextField(text: $memo) {
                    Text(verbatim: "メモ (任意)")
                }
                .accessibilityIdentifier("feedback_memo_field")
                Button {
                    shareFeedbackFile()
                } label: {
                    Text(verbatim: "ファイルを作って送る")
                }
                .accessibilityIdentifier("feedback_share")
                Button(role: .cancel) {
                } label: {
                    Text(verbatim: "やめる")
                }
            } message: {
                Text(verbatim: recordingFileURL != nil ? "読書中の動画と問いの中身を1つのファイルにします" : "この読書の動画は残っていません\n問いの中身だけを1つのファイルにします")
            }
            .alert(Text(verbatim: "ファイルを作れませんでした"), isPresented: Binding(get: { failureGuide != nil }, set: { if !$0 { failureGuide = nil } })) {
                Button(role: .cancel) {
                } label: {
                    Text(verbatim: "閉じる")
                }
            } message: {
                // 失敗の案内が無い間は alert を出していないため、空の文は画面に出ない
                Text(verbatim: failureGuide ?? "")
            }
            .sheet(item: $sharedFeedbackFile) { sharedFeedbackFile in
                ActivityView(activityItems: [sharedFeedbackFile.fileURL])
            }
        }
    }

    /// この読書の動画のファイル。残っていない時は nil。
    private var recordingFileURL: URL? {
        let fileURL = feedbackRecordingFileURL(directoryURL: feedbackRecordingsDirectoryURL, readingSessionID: readingSession.id)
        return FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) ? fileURL : nil
    }

    /// フィードバックのファイルを作り、共有シートを出す。作れなかった時は案内を出す。
    private func shareFeedbackFile() {
        let createdDateTime = Date()
        deleteSharedFeedbackFiles(workingDirectoryURL: URL.temporaryDirectory)
        do {
            sharedFeedbackFile = SharedFeedbackFile(
                fileURL: try writeFeedbackFile(
                    feedback: makeFeedback(
                        readingSession: readingSession,
                        pressedQuestion: pressedQuestion,
                        memo: memo,
                        promptCandidates: currentPromptCandidates,
                        createdDateTime: createdDateTime,
                        bundleInfo: Bundle.main.infoDictionary ?? [:],
                        osVersion: deviceOSVersion
                    ),
                    videoURL: recordingFileURL,
                    // 送った後のファイルを保存データと分けるため、一時ディレクトリに置く (消す時は `deleteSharedFeedbackFiles`)。
                    workingDirectoryURL: URL.temporaryDirectory,
                    directoryName: feedbackDirectoryName(createdDateTime: createdDateTime)
                )
            )
        } catch {
            failureGuide = String(describing: error)
        }
    }

    /// ボタンを押した時に、このビルドが問いを作る・答えを判定するのに使う指示の文の候補。開発用のビルドでは開発者メニューで選んだ値。
    private var currentPromptCandidates: (question: QuestionPromptCandidate, judgement: JudgementPromptCandidate) {
        #if DEBUG
            promptCandidateSelection(
                storedQuestionPromptCandidate: storedQuestionPromptCandidate,
                storedJudgementPromptCandidate: storedJudgementPromptCandidate,
                hasDeveloperMenu: hasDeveloperMenu
            )
        #else
            promptCandidateSelection(storedQuestionPromptCandidate: nil, storedJudgementPromptCandidate: nil, hasDeveloperMenu: hasDeveloperMenu)
        #endif
    }
}

/// 共有シートで送るフィードバックのファイル。共有シートを出す `sheet(item:)` が、ファイルを作るたびに出し直すための識別子を持つ。
private struct SharedFeedbackFile: Identifiable {
    /// 作ったファイルの URL。作るたびに日時の入った名前になるため、識別子にも使う。
    let fileURL: URL

    /// 識別子。ファイルの URL。
    var id: URL {
        fileURL
    }
}

/// iOS の共有シート (`UIActivityViewController`)。SwiftUI の `ShareLink` は押した時にファイルを作れないため、作ったファイルを渡して出す。
private struct ActivityView: UIViewControllerRepresentable {
    /// 共有するもの。
    let activityItems: [Any]

    /// `activityItems` を共有する共有シートを作って返す。
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    /// 共有シートは開いた後に中身を変えないため、何もしない。第一引数のラベルの省略は `UIViewControllerRepresentable` の要求の形に合わせている。
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
