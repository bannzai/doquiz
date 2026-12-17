#if DEBUG
    import CoreText
    import OSLog
    import SwiftUI
    import UIKit

    /// 見本の読書の画面が、録画の始めと終わりの合図に書くログ。
    ///
    /// 見本の録画を作る workflow (`.github/workflows/sample-reading-recording.yml`) が、Simulator のログでこの合図を待って録画を始め、止める。
    /// 止める合図は、最後のページを開いた時ではなく、最後のページを開いたまま 3 秒たった時に書く。
    /// 最後のページを開いた時に止めると、めくりの途中で録画が終わり、最後のページが落ち着いた画面が動画に入らないため。
    /// 読書アプリを模倣した見た目の台本 (`SampleReadingAppLookView`) も、同じ合図を書く。
    let sampleReadingLogger = Logger(subsystem: "app.bannzai.doquiz", category: "sample-reading")

    /// 開発者メニューから開く、見本の読書の画面の設定。本・書き方の向き・ルビ・ページ番号を選んで、見本の本を読み始める。
    ///
    /// 電子書籍のアプリで起きること (縦書きと横書き・ルビ・横に送るページめくり・ページ番号・触ると出るメニュー) を、
    /// 正解の本文が分かっている見本の本で再現し、その画面の録画から問いまでを通しで確かめるために使う (`runSampleReadingPipeline`)。
    /// ほかの会社の読書アプリの名前・ロゴ・見た目は写さない。
    struct SampleReadingSettingsView: View {
        /// 読む本。既定をこのアプリのために書いた本にしているのは、本文のページだけの短い本から確かめ始めるため。
        @State private var book = sampleReadingMisakiBook
        /// 読む時の書き方の向き。既定を横書きにしているのは、本文の抽出が先に確かめられた向き (`VisionPageTextExtractorTests`) から始めるため。
        @State private var writingDirection = SampleReadingWritingDirection.horizontal
        /// ルビを付けるか。既定で付けるのは、電子書籍の多くの本文にルビがあり、録画にもルビが映る形を既定にするため。
        @State private var showsRuby = true
        /// 下端にページ番号を出すか。既定で出すのは、電子書籍のアプリの多くが初期の設定でページの位置を出すため。
        @State private var showsPageNumber = true
        /// 見本の本を読んでいる間か。
        @State private var isReading = false

        var body: some View {
            List {
                Section {
                    ForEach(sampleReadingBooks) { sampleReadingBook in
                        Button {
                            book = sampleReadingBook
                            // 本を選んだ時は、その本を録画する向きとルビにする (録画の workflow の UI テストが、本を選ぶだけで録画と同じ画面にするため)
                            writingDirection = sampleReadingBook.recordedWritingDirections[0]
                            showsRuby = sampleReadingBook.showsRuby
                        } label: {
                            HStack {
                                Text(verbatim: "\(sampleReadingBook.title) (\(sampleReadingBook.author))")
                                Spacer()
                                if sampleReadingBook.id == book.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                        .accessibilityIdentifier("sample_reading_book_\(sampleReadingBook.id)")
                    }
                } header: {
                    Text(verbatim: "本")
                }
                Section {
                    Picker(selection: $writingDirection) {
                        Text(verbatim: "横書き").tag(SampleReadingWritingDirection.horizontal)
                        Text(verbatim: "縦書き").tag(SampleReadingWritingDirection.vertical)
                    } label: {
                        Text(verbatim: "書き方の向き")
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("sample_reading_writing_direction")
                    Toggle(isOn: $showsRuby) {
                        Text(verbatim: "ルビを付ける")
                    }
                    .accessibilityIdentifier("sample_reading_shows_ruby")
                    Toggle(isOn: $showsPageNumber) {
                        Text(verbatim: "ページ番号を出す")
                    }
                    .accessibilityIdentifier("sample_reading_shows_page_number")
                } header: {
                    Text(verbatim: book.title)
                } footer: {
                    Text(verbatim: "横書きは左へ 縦書きは右へ送ると次のページに進む\nページを軽く触るとメニューが出る")
                }
                Section {
                    Button {
                        isReading = true
                    } label: {
                        Text(verbatim: "読み始める")
                    }
                    .accessibilityIdentifier("sample_reading_start")
                }
                Section {
                    // 見た目と台本のボタン (約 40 個) は別の画面に置く。この画面に並べると、見本の本を読む画面を開いている間も UI テストが
                    // 画面の要素を問い合わせるたびに数え直し、見本の本を最後のページまでめくる UI テストが 132〜174 秒から 239 秒、
                    // ボタンを 6 個足すと 500 秒を超えて録画の待ちの上限を過ぎた (run 47541867721・47656641193。ボタンの数が原因というのは、
                    // この 2 回の所要時間からの見立て)
                    NavigationLink {
                        SampleReadingAppLookListView()
                    } label: {
                        Text(verbatim: "読書アプリを模倣した見た目と台本")
                    }
                    .accessibilityIdentifier("sample_reading_app_looks_entrance")
                }
            }
            .navigationTitle(Text(verbatim: "見本の読書の画面"))
            .fullScreenCover(isPresented: $isReading) {
                SampleReadingView(book: book, writingDirection: writingDirection, showsRuby: showsRuby, showsPageNumber: showsPageNumber)
            }
        }
    }

    /// 読書アプリを模倣した見た目で読む画面と、台本を再生する画面を開く一覧。見本の読書の画面の設定から開く。
    struct SampleReadingAppLookListView: View {
        /// 開いている、読書アプリを模倣した見た目の画面。開いていない時は nil。
        @State private var appLookPresentation: SampleReadingAppLookPresentation?
        /// 読書アプリを模倣した見た目で読む本。最初はビジネス書 (見本の本の一覧の先頭)。
        @State private var appBook = sampleReadingBusinessBook
        /// 台本を全部続けて再生している並べ方。再生していない時は nil。
        @State private var scenarioSequenceLayout: SampleReadingAppLayout?

        var body: some View {
            List {
                Section {
                    Picker(selection: $appBook) {
                        ForEach(sampleReadingAppBooks, id: \.self) { book in
                            Text(verbatim: book.title).tag(book)
                        }
                    } label: {
                        Text(verbatim: "読む本")
                    }
                    .accessibilityIdentifier("sample_reading_app_book")
                    ForEach(sampleReadingAppLooks, id: \.self) { look in
                        Button {
                            appLookPresentation = .reading(look: look, book: appBook)
                        } label: {
                            Text(verbatim: look.displayName)
                        }
                        .accessibilityIdentifier("sample_reading_look_\(look.id)")
                    }
                } header: {
                    Text(verbatim: "読書アプリを模倣した見た目で読む")
                } footer: {
                    Text(verbatim: "本物の読書アプリの画面ではなく\n配置と動きだけを似せた画面")
                }
                Section {
                    ForEach(sampleReadingScenarioRecordings, id: \.self) { recording in
                        Button {
                            appLookPresentation = .scenario(recording: recording)
                        } label: {
                            Text(verbatim: recording.displayName)
                        }
                        .accessibilityIdentifier("sample_reading_scenario_\(recording.recordingName)")
                    }
                    ForEach(SampleReadingAppLayout.allCases, id: \.self) { layout in
                        Button {
                            scenarioSequenceLayout = layout
                        } label: {
                            Text(verbatim: "\(layout.displayName)の台本を全部続けて再生する")
                        }
                        .accessibilityIdentifier("sample_reading_scenarios_\(layout.rawValue)")
                    }
                } header: {
                    Text(verbatim: "台本を再生する")
                } footer: {
                    Text(verbatim: "doquiz から読書アプリへ移って読み\ndoquiz に戻るまでを自動で再生する")
                }
            }
            .navigationTitle(Text(verbatim: "読書アプリを模倣した見た目"))
            .fullScreenCover(item: $scenarioSequenceLayout) { layout in
                SampleReadingScenarioSequenceView(recordings: sampleReadingScenarioRecordings.filter { $0.look.layout == layout })
            }
            .fullScreenCover(item: $appLookPresentation) { appLookPresentation in
                switch appLookPresentation {
                case .reading(let look, let book):
                    SampleReadingAppLookView(look: look, book: book, recording: nil)
                case .scenario(let recording):
                    SampleReadingAppLookView(look: recording.look, book: recording.book, recording: recording)
                }
            }
        }
    }

    /// 見本の本を、電子書籍のアプリのようにページをめくって読む画面。
    ///
    /// ページは `sampleReadingPages` の順に並べる。出典のある本は、表紙・目次・索引・奥付のページと、本文のページの上に出す表示
    /// (読書アプリの操作中の表示・iOS の通知に似た表示。ページを開いてから `sampleReadingOverlayVisibleSeconds` 秒だけ出す) を含む。
    /// ページ番号は、本文の抽出が本文でない行として除く下端の帯に置く (`isNonBodyLine`)。
    /// メニュー (本の名前と閉じるボタン) は、ページを触った時だけ出す。
    struct SampleReadingView: View {
        /// 読む本。
        let book: SampleReadingBook
        /// 書き方の向き。
        let writingDirection: SampleReadingWritingDirection
        /// ルビを付けるか。
        let showsRuby: Bool
        /// 下端にページ番号を出すか。
        let showsPageNumber: Bool
        /// 開いているページの `pages` の中の位置。
        @State private var pageIndex = 0
        /// 開いているページの上の表示 (`SampleReadingPage.overlay`) を出しているか。
        @State private var showsOverlay = false
        /// メニューを出しているか。開いた時は出さない (電子書籍のアプリと同じく、本文だけの画面から読み始めるため)。
        @State private var showsMenu = false
        /// 録画が始まった合図を待ち終えたか (合図が来た時と、来ないまま上限 `sampleReadingRecordingStartedTimeout` が過ぎた時に true)。
        /// UI テストはページ番号の accessibility の値でこれを読み、待ち終えてから 1 ページ目で止まる秒数を数え始める。
        @State private var hasFinishedWaitingForRecordingStart = false
        /// 画面を閉じる操作。
        @Environment(\.dismiss) private var dismiss

        /// 画面に並べるページ。読む順。
        private var pages: [SampleReadingPage] {
            sampleReadingPages(book: book)
        }

        var body: some View {
            ZStack {
                // 白より少し黄みのある紙の色。電子書籍のアプリの初期の背景に近い色にしている。
                Color(red: 0.98, green: 0.97, blue: 0.94).ignoresSafeArea()
                TabView(selection: $pageIndex) {
                    ForEach(pages.indices, id: \.self) { index in
                        Group {
                            if pages[index].kind == .body {
                                SampleReadingPageText(
                                    attributedPage: sampleReadingAttributedPage(
                                        pageMarkup: pages[index].markup,
                                        writingDirection: writingDirection,
                                        showsRuby: showsRuby
                                    ),
                                    writingDirection: writingDirection
                                )
                            } else {
                                SampleReadingFrontOrBackMatterPage(page: pages[index])
                            }
                        }
                        .padding(sampleReadingTextInsets)
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                // 縦書きの本は右から左へ読み進めるため、次のページを左に置き、右へ送って進むようにする。
                .environment(\.layoutDirection, writingDirection == .vertical ? .rightToLeft : .leftToRight)
                .contentShape(Rectangle())
                .onTapGesture {
                    showsMenu.toggle()
                }
                .accessibilityIdentifier("sample_reading_pages")
                if showsOverlay, let overlay = pages[pageIndex].overlay {
                    switch overlay {
                    case .readingAppControls:
                        SampleReadingAppControlsOverlay(
                            lines: sampleReadingReadingAppControlsLines(book: book, pageNumber: pageIndex + 1, pageCount: pages.count),
                            progress: Double(pageIndex + 1) / Double(pages.count),
                            close: nil
                        )
                        .accessibilityIdentifier("sample_reading_app_controls")
                    case .systemNotification:
                        SampleReadingNotificationOverlay(
                            systemImageName: "calendar",
                            // 通知の行はアプリの名前・時刻・題・本文の順のため、時刻を末尾に回して、アプリの名前・題・本文・時刻の順で渡す
                            lines: [sampleReadingSystemNotificationLines[0]] + sampleReadingSystemNotificationLines.dropFirst(2) + [sampleReadingSystemNotificationLines[1]]
                        )
                        .accessibilityIdentifier("sample_reading_system_notification")
                    }
                }
                VStack {
                    if showsMenu {
                        HStack {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.title3)
                            }
                            .accessibilityLabel(Text(verbatim: "閉じる"))
                            .accessibilityIdentifier("sample_reading_close")
                            Spacer()
                            Text(verbatim: book.title)
                                .font(.headline)
                            Spacer()
                        }
                        .padding()
                        .background(.bar)
                    }
                    Spacer()
                    if showsPageNumber {
                        Text(verbatim: "\(pageIndex + 1) / \(pages.count)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            // 8pt は、ページ番号を安全な領域の下端の近くに置き、本文の枠の下の余白 (`sampleReadingTextInsets` の 64pt) の中に収めて、
                            // 本文の抽出が本文でない行として除く下端の帯に入れるため。
                            .padding(.bottom, 8)
                            .accessibilityIdentifier("sample_reading_page_number")
                            // 待ち終えたかを画面に描かず UI テストへ渡すため、ページ番号の accessibility の値に置く
                            // (要素を足すと、UI テストが要素を問い合わせるたびに数える数が増えるため。設定の画面の見た目と台本のボタンの所のコメント)
                            .accessibilityValue(
                                Text(
                                    verbatim: hasFinishedWaitingForRecordingStart
                                        ? sampleReadingRecordingStartWaitFinishedValue : sampleReadingRecordingStartWaitingValue
                                )
                            )
                    }
                }
            }
            .task {
                // 録画が始まった合図を受け取る準備をしてから、録画を始める合図を書く (合図を書いた後に準備すると、早く来た合図を取りこぼすため)
                let recordingStarted = sampleReadingRecordingStartedSignal()
                // 本と向きを書くのは、録画の workflow が 1 回の xcodebuild で全部の本をめくる間に、どの録画のファイルに書くかを決めるため
                sampleReadingLogger.notice("sample reading opened \(book.id, privacy: .public)-\(writingDirection.rawValue, privacy: .public)")
                await recordingStarted.wait(timeout: sampleReadingRecordingStartedTimeout)
                hasFinishedWaitingForRecordingStart = true
            }
            .task(id: pageIndex) {
                showsOverlay = pages[pageIndex].overlay != nil
                guard (try? await Task.sleep(for: .seconds(sampleReadingOverlayVisibleSeconds))) != nil else { return }
                showsOverlay = false
            }
            .task(id: pageIndex) {
                guard pageIndex == pages.count - 1 else { return }
                // 3 秒は、録画の workflow が止める前に、最後のページが落ち着いた画面が録画に書かれるのを待つ長さ
                // (めくりの動きは 0.5 秒ほどで終わる。https://github.com/bannzai/doquiz/actions/runs/46373103229 の録画で実測)。
                // ページを戻すと task が取り消され、合図を書かない。
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                sampleReadingLogger.notice("sample reading stayed on last page \(book.id, privacy: .public)-\(writingDirection.rawValue, privacy: .public)")
            }
        }
    }

    /// 見本の読書の画面が録画の始まりの合図を待っている間の、ページ番号の accessibility の値。
    let sampleReadingRecordingStartWaitingValue = "waiting-for-recording-start"

    /// 見本の読書の画面が録画の始まりの合図を待ち終えた後の、ページ番号の accessibility の値。
    /// UI テスト (`DoquizUITests/SampleReadingScreen.swift` の `waitForRecordingStart`) は、アプリの定義を読めないため同じ文字列を書いて待つ。
    let sampleReadingRecordingStartWaitFinishedValue = "recording-start-wait-finished"

    /// 本文のページの上の表示を、ページを開いてから出しておく秒数。
    ///
    /// 2 秒は、録画から 1 秒ごとに取り出す画面 (`readingPauseAfterEachImage`) に、表示のある画面と無い画面の両方が入る長さ
    /// (UI テストは各ページで 3 秒止まる。`DoquizUITests/SampleReadingTests.swift` の `pageDwellSeconds`)。読書アプリのメニューや通知も、出てしばらくすると消える。
    let sampleReadingOverlayVisibleSeconds = 2

    /// 見本の読書の画面で、安全な領域から本文の枠までの余白。
    ///
    /// 上と下を広めに取るのは、本文の行が、本文の抽出が上端と下端の帯 (`nonBodyBandHeight`) に置かれた本文でない行を除く処理に掛からないようにするため。
    /// 左右の 28pt は、電子書籍のアプリの初期の余白に近い値にしている。
    let sampleReadingTextInsets = EdgeInsets(top: 48, leading: 28, bottom: 64, trailing: 28)

    /// 見本の本の 1 ページの本文を Core Text で描く。SwiftUI の `Text` は縦書きとルビを描けないため、UIKit の view で描く。
    struct SampleReadingPageText: UIViewRepresentable {
        /// 描く本文 (`sampleReadingAttributedPage`)。
        let attributedPage: NSAttributedString
        /// 書き方の向き。縦書きの時は、行を右から左へ並べる。
        let writingDirection: SampleReadingWritingDirection

        /// 背景を透かして描く view を作る。
        func makeUIView(context: Context) -> SampleReadingPageTextUIView {
            let pageTextView = SampleReadingPageTextUIView()
            pageTextView.isOpaque = false
            pageTextView.backgroundColor = .clear
            // 大きさが変わった時に描き直す (既定の .scaleToFill だと、前の大きさで描いた絵が引き伸ばされる)。
            pageTextView.contentMode = .redraw
            return pageTextView
        }

        // 第一引数のラベルの `_` は、UIViewRepresentable の要件の形のため。
        /// 描く本文と向きを渡して描き直す。
        func updateUIView(_ uiView: SampleReadingPageTextUIView, context: Context) {
            uiView.attributedPage = attributedPage
            uiView.writingDirection = writingDirection
            uiView.setNeedsDisplay()
        }
    }

    /// `SampleReadingPageText` が使う、本文を Core Text で描く UIKit の view。
    final class SampleReadingPageTextUIView: UIView {
        /// 描く本文。
        var attributedPage = NSAttributedString()
        /// 書き方の向き。
        var writingDirection = SampleReadingWritingDirection.horizontal

        /// view の枠いっぱいに本文を描く。枠に収まらない文は描かない (見本の本文は収まる量にしている。`SampleReadingBook.bodyPageMarkups`)。
        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext() else { return }
            // Core Text は左下を原点に描くため、UIKit の左上を原点にした座標を上下に反転してから描く。
            context.textMatrix = .identity
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            CTFrameDraw(sampleReadingFrame(attributedPage: attributedPage, writingDirection: writingDirection, size: bounds.size), context)
        }
    }

    /// 見本の本の、本文でないページ (表紙・目次・索引・奥付) を横書きで描く。
    ///
    /// 本文より小さい文字にするのは、奥付の行 (底本・入力者・校正者・青空文庫の記載) が 1 画面に収まるようにするため。
    struct SampleReadingFrontOrBackMatterPage: View {
        /// 描くページ。
        let page: SampleReadingPage

        var body: some View {
            Text(verbatim: page.markup)
                // 表紙は本の名前と著者を大きく真ん中に、ほかは小さい文字で上から並べる (本の体裁に近づけるため)
                .font(page.kind == .cover ? .title : .system(size: 13))
                .multilineTextAlignment(page.kind == .cover ? .center : .leading)
                .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.1))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: page.kind == .cover ? .center : .topLeading)
        }
    }

    /// 読書アプリの操作中の画面に似た表示 (上のバー・下のバーと進み具合)。ほかの会社の読書アプリの名前・ロゴ・見た目は写さない。
    /// 見本の読書の画面の操作中の表示と、読書アプリを模倣した見た目の画面のメニューに使う。
    struct SampleReadingAppControlsOverlay: View {
        /// 上のバーと下のバーに出す行。上のバーは左端・真ん中 (本の名前)・右端の順、下のバーは位置・残り・メニューの順。
        let lines: (top: [String], bottom: [String])
        /// 読み進めた割合 (0 から 1)。
        let progress: Double
        /// 閉じるボタンを押した時の操作。nil の時は閉じるボタンを出さない。
        let close: (() -> Void)?

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    if let close {
                        Button(action: close) {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel(Text(verbatim: "閉じる"))
                        .accessibilityIdentifier("sample_reading_look_close")
                    }
                    Text(verbatim: lines.top[0])
                    Spacer()
                    Text(verbatim: lines.top[1]).font(.headline)
                    Spacer()
                    ForEach(lines.top.dropFirst(2), id: \.self) { topLine in
                        Text(verbatim: topLine)
                    }
                }
                .padding()
                .background(.bar)
                Spacer()
                VStack(spacing: 8) {
                    ProgressView(value: progress)
                    HStack {
                        Text(verbatim: lines.bottom[0])
                        Spacer()
                        Text(verbatim: lines.bottom[1])
                    }
                    .font(.footnote)
                    HStack {
                        ForEach(lines.bottom.dropFirst(2), id: \.self) { menuName in
                            Text(verbatim: menuName).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding()
                .background(.bar)
            }
        }
    }

    /// iOS の通知に似た表示 (上端に出る角の丸い帯)。集中モード・メッセージ・カレンダーの通知に使う。
    struct SampleReadingNotificationOverlay: View {
        /// 左に出す SF Symbols の名前。
        let systemImageName: String
        /// 通知に出す行。アプリの名前 (集中モードは名前)・題・本文・時刻の順。
        let lines: [String]

        var body: some View {
            VStack {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: systemImageName)
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(verbatim: lines[0]).font(.subheadline.bold())
                            Spacer()
                            Text(verbatim: lines[lines.count - 1]).font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach(lines.dropFirst().dropLast(), id: \.self) { line in
                            Text(verbatim: line).font(.subheadline)
                        }
                    }
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 8)
                Spacer()
            }
        }
    }
    /// `attributedPage` を、左下を原点にした `size` の枠に、`writingDirection` の向きで組んだ Core Text の frame を返す。
    ///
    /// 画面の描画と、見本の本文が枠に収まるかを確かめるテストが、同じ組み方を使うために 1 か所に置く。
    nonisolated func sampleReadingFrame(attributedPage: NSAttributedString, writingDirection: SampleReadingWritingDirection, size: CGSize) -> CTFrame {
        CTFramesetterCreateFrame(
            CTFramesetterCreateWithAttributedString(attributedPage),
            CFRange(location: 0, length: 0),
            CGPath(rect: CGRect(origin: .zero, size: size), transform: nil),
            [
                kCTFrameProgressionAttributeName as String: NSNumber(
                    value: (writingDirection == .vertical ? CTFrameProgression.rightToLeft : CTFrameProgression.topToBottom).rawValue
                )
            ] as CFDictionary
        )
    }
#endif
