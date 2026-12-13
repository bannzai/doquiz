import SwiftUI

/// 開発者メニューを開くボタン。画面の toolbar に置く。
///
/// 開発用のビルド (DEBUG) では全部の切り替えのある開発者メニュー (`DeveloperMenuView`) を、TestFlight で配ったビルドではフィードバックの切り替えだけの
/// 開発者メニューを開く。TestFlight のビルドにほかの切り替え (偽の購入・偽のクイズ等) を出さないのは、issue が TestFlight のビルドに要るとした
/// のが入口とフィードバックの切り替えだけで、配るビルドに偽の動きの切り替えを入れないため (`documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)。
/// 出すかどうかは置く側が `showsDeveloperMenu` で決める。
struct DeveloperMenuEntrance: View {
    var body: some View {
        NavigationLink {
            #if DEBUG
                DeveloperMenuView()
            #else
                List {
                    DeveloperMenuFeedbackSection()
                }
                .navigationTitle(Text(verbatim: "開発者メニュー"))
            #endif
        } label: {
            Image(systemName: "wrench.and.screwdriver")
        }
        .accessibilityLabel(Text(verbatim: "開発者メニュー"))
        .accessibilityIdentifier("developer_menu_entrance")
    }
}

/// 開発者メニューの、フィードバックの機能を ON/OFF する section。開発用のビルドと TestFlight で配ったビルドの両方の開発者メニューに出す。
///
/// ON の間は、読書中に取り込んだ画面を動画に残し、クイズの画面と履歴の読書の画面にフィードバックのボタン (`FeedbackButton`) を出す。
/// OFF にした時は、残っている動画 (`deleteAllFeedbackRecordings`) と、送るために作ったファイル (`deleteSharedFeedbackFiles`) を全部消す。
struct DeveloperMenuFeedbackSection: View {
    /// フィードバックの機能を ON にしているか。既定を false にした理由は `FeedbackButton.isFeedbackEnabled`。
    @AppStorage(feedbackEnabledKey) private var isFeedbackEnabled = false
    /// フィードバックの動画を置くディレクトリ。
    @Environment(\.feedbackRecordingsDirectoryURL) private var feedbackRecordingsDirectoryURL

    var body: some View {
        Section {
            Button {
                isFeedbackEnabled.toggle()
                if !isFeedbackEnabled {
                    deleteAllFeedbackRecordings(directoryURL: feedbackRecordingsDirectoryURL)
                    deleteSharedFeedbackFiles(workingDirectoryURL: URL.temporaryDirectory)
                }
            } label: {
                HStack {
                    Text(verbatim: "フィードバックの機能を切り替える")
                    Spacer()
                    Text(verbatim: isFeedbackEnabled ? "オン" : "オフ")
                        .accessibilityIdentifier("developer_menu_feedback_state")
                }
            }
            .accessibilityIdentifier("developer_menu_toggle_feedback")
        } header: {
            Text(verbatim: "フィードバック")
        } footer: {
            Text(
                verbatim:
                    "オンの間は 読書中に取り込んだ画面を動画として端末に残し\nクイズと履歴の画面のボタンから 動画と問いの中身を1つのファイルにして送れる\n動画は新しい読書の\(feedbackRecordingKeptReadingSessionCount)回分だけ残し オフにすると全部消す"
            )
        }
    }
}
