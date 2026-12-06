#if DEBUG
    import SwiftUI

    /// スクロールの形の見た目の、画面の高さと送れる量の最大 (本文の高さから画面の高さを引いた値。点)。
    struct SampleReadingScrollGeometry: Equatable {
        /// 画面 (スクロールの見える範囲) の高さ。
        let screenHeight: CGFloat
        /// 送れる量の最大。
        let maxScrollOffset: CGFloat
    }

    /// 開発者メニューから開く、読書アプリを模倣した見た目の画面の開き方。
    enum SampleReadingAppLookPresentation: Identifiable {
        /// 見た目 `look` で本 `book` を、触ってめくる・スクロールして読む。
        case reading(look: SampleReadingAppLook, book: SampleReadingAppBook)
        /// 台本 `recording` を自動で再生する (見た目と本は台本が持つ)。
        case scenario(recording: SampleReadingScenarioRecording)

        /// 開き方を見分ける (`fullScreenCover(item:)` に渡すため)。
        var id: String {
            switch self {
            case .reading(let look, let book):
                "\(look.id)-\(book.id)"
            case .scenario(let recording):
                recording.recordingName
            }
        }
    }

    /// 読書アプリを模倣した見た目 `look` で、見本の本 `book` を読む画面。
    ///
    /// 台本 `recording` を渡した時は、台本の歩を順に出し、doquiz と読書アプリの間を移る画面と、
    /// 速くめくる・戻る・めくりかけて止める・スクロールする・メニューや通知を出す動きを、アプリの中のアニメーションで写す。
    /// UI テストの払う操作ではなく、アプリの中で動かすのは、1 ページ 1 秒未満で続けてめくる速さとスクロールの量を、録画ごとに同じにするため。
    /// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) は、既存の見本の読書の画面と同じ合図のログで録画を始め、止める。
    /// 台本を渡さない時は、横に払ってめくる (縦書きは右へ払って進む)・縦にスクロールする・触るとメニューが出る、読書アプリの操作で読む。
    /// 読書の画面は台本のどの場面でも下に置いたままにし、doquiz・ホーム画面・本の一覧はその上に重ねる (読書の画面のめくった位置とスクロールの位置を、別の画面から戻った時に保つため)。
    struct SampleReadingAppLookView: View {
        /// 見た目。
        let look: SampleReadingAppLook
        /// 読む本。
        let book: SampleReadingAppBook
        /// 自動で再生する台本。無い時は nil。
        let recording: SampleReadingScenarioRecording?
        /// 台本を最後まで再生し終えた時の操作。nil の時は、閉じるボタンを出す。
        let onScenarioFinished: (() -> Void)?
        /// 録画を始める合図を書いてから、台本の最初の歩を出し続ける秒数に足す秒数。
        let leadInSeconds: Double
        /// 出している場面。
        @State private var scene: SampleReadingScenarioScene
        /// 場面に重ねている表示。無い時は nil。
        @State private var overlay: SampleReadingScenarioOverlay?
        /// めくる形の見た目で開いているページの位置。
        @State private var pageIndex = 0
        /// スクロールの形の見た目で送った位置。
        @State private var scrollPosition = ScrollPosition(edge: .top)
        /// スクロールの形の見た目の、画面の高さと送れる量の最大。台本の送る量を点に直すために持つ。
        @State private var scrollGeometry = SampleReadingScrollGeometry(screenHeight: 0, maxScrollOffset: 0)
        /// 台本を最後まで再生し終えたか。終えると閉じるボタンを出す。
        @State private var isScenarioFinished = false
        /// 画面を閉じる操作。
        @Environment(\.dismiss) private var dismiss

        // 場面と表示の初期値を、台本を渡したかで変えるため (渡した時は台本の最初の歩、読む時は読書の画面の始め) に init を書く。
        /// - Parameters:
        ///   - look: 見た目
        ///   - book: 読む本
        ///   - recording: 自動で再生する台本。無い時は nil
        ///   - onScenarioFinished: 台本を最後まで再生し終えた時の操作。nil の時は、閉じるボタンを出す
        ///   - leadInSeconds: 録画を始める合図を書いてから、台本の最初の歩を出し続ける秒数に足す秒数。既定の 0 は、台本の最初の歩の長さだけで録画の遅れを吸収できる時
        init(
            look: SampleReadingAppLook,
            book: SampleReadingAppBook,
            recording: SampleReadingScenarioRecording?,
            onScenarioFinished: (() -> Void)? = nil,
            leadInSeconds: Double = 0
        ) {
            self.leadInSeconds = leadInSeconds
            self.look = look
            self.book = book
            self.recording = recording
            self.onScenarioFinished = onScenarioFinished
            _scene = State(initialValue: recording?.steps.first?.scene ?? (look.layout == .scrolling ? .scroll(screens: 0) : .page(index: 0)))
            _overlay = State(initialValue: recording?.steps.first?.overlay)
        }

        var body: some View {
            ZStack {
                reader
                switch scene {
                case .doquizBook:
                    SampleReadingDoquizMockView(bookTitle: book.title, isReturning: false)
                case .screenRecordingPrompt:
                    ZStack {
                        SampleReadingDoquizMockView(bookTitle: book.title, isReturning: false)
                        SampleReadingScreenRecordingPromptMockView()
                    }
                case .homeScreen:
                    SampleReadingHomeScreenMockView()
                case .library:
                    SampleReadingLibraryMockView()
                case .pageTurn(let from, let to, let progress):
                    pageTurn(fromPageIndex: from, toPageIndex: to, progress: progress)
                case .page, .scroll, .scrollEnd:
                    EmptyView()
                case .doquizReturn:
                    SampleReadingDoquizMockView(bookTitle: book.title, isReturning: true)
                }
                switch overlay {
                case .readingAppMenu:
                    SampleReadingAppMenuOverlay(
                        bookTitle: book.title,
                        // スクロールの形は送った位置から進み具合を求めず、真ん中の 0.5 に固定する。進み具合の棒は本文でない表示の飾りで、
                        // 比べる行 (`sampleReadingReadingAppMenuLines`) に入れておらず、値が台本の位置と合わなくても比べ方に影響しないため
                        progress: look.layout == .scrolling ? 0.5 : Double(pageIndex + 1) / Double(book.pageMarkups.count)
                    ) {
                        dismiss()
                    }
                case .dictionary:
                    SampleReadingDictionaryOverlay()
                case .highlightMenu:
                    SampleReadingHighlightMenuOverlay()
                case .focusNotification:
                    SampleReadingNotificationOverlay(
                        systemImageName: "moon.fill", lines: sampleReadingFocusNotificationLines
                    )
                case .messageNotification:
                    SampleReadingNotificationOverlay(
                        systemImageName: "message.fill", lines: sampleReadingMessageNotificationLines
                    )
                case .calendarNotification:
                    SampleReadingNotificationOverlay(
                        systemImageName: "calendar", lines: sampleReadingCalendarNotificationLines
                    )
                case nil:
                    EmptyView()
                }
                if isScenarioFinished {
                    VStack {
                        HStack {
                            Button {
                                dismiss()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.title)
                            }
                            .accessibilityLabel(Text(verbatim: "閉じる"))
                            .accessibilityIdentifier("sample_reading_scenario_close")
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding()
                }
            }
            .onAppear {
                if let recording {
                    // 合図の末尾を台本の名前にするのは、録画の workflow がこの末尾からファイルの名前を作るため
                    sampleReadingLogger.notice("sample reading opened \(recording.recordingName, privacy: .public)")
                }
            }
            .task {
                if let recording {
                    await playScenario(recording: recording)
                }
            }
        }

        /// 本文の文字の色。
        private var textColor: Color {
            Color(cgColor: look.theme.textColor)
        }

        /// 背景の色。
        private var backgroundColor: Color {
            Color(
                red: look.theme.backgroundColorComponents.red, green: look.theme.backgroundColorComponents.green, blue: look.theme.backgroundColorComponents.blue
            )
        }

        /// 読書の画面。背景の色・上端の本の名前・下端のページ番号と、見た目ごとの本文 (めくる形か、スクロールの形)。
        private var reader: some View {
            ZStack {
                backgroundColor.ignoresSafeArea()
                if look.layout == .scrolling {
                    scrollingReader
                } else {
                    pagedReader
                }
                VStack {
                    // 上端の本の名前と下端のページ番号は、本文の抽出が上端と下端の帯 (`nonBodyBandHeight`) に置かれた行として扱う位置に出す
                    Text(verbatim: book.title)
                        .font(.caption)
                        .padding(.top, 4)
                        .accessibilityIdentifier("sample_reading_app_look_running_head")
                    Spacer()
                    if look.layout != .scrolling {
                        Text(verbatim: "\(pageIndex + 1) / \(book.pageMarkups.count)")
                            .font(.footnote)
                            .padding(.bottom, 8)
                            .accessibilityIdentifier("sample_reading_app_look_page_number")
                    }
                }
                // 0.6 は、電子書籍のアプリが本の名前とページ番号を本文より薄く出すのに近い濃さ
                .foregroundStyle(textColor.opacity(0.6))
                .allowsHitTesting(false)
            }
        }

        /// `pageIndex` ページ目の本文。
        /// - Parameter pageIndex: ページの位置
        private func pageText(pageIndex: Int) -> some View {
            SampleReadingPageText(
                attributedPage: sampleReadingAppAttributedPage(pageMarkup: book.pageMarkups[pageIndex], look: look),
                writingDirection: look.layout.writingDirection
            )
            .padding(sampleReadingTextInsets)
        }

        /// めくる形の本文。縦書きの見た目は右から左へ読み進めるため、次のページを左に置き、右へ払って進む。
        private var pagedReader: some View {
            TabView(selection: $pageIndex) {
                ForEach(book.pageMarkups.indices, id: \.self) { index in
                    pageText(pageIndex: index)
                        .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .environment(\.layoutDirection, look.layout.writingDirection == .vertical ? .rightToLeft : .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture {
                toggleMenu()
            }
            .accessibilityIdentifier("sample_reading_app_look_pages")
        }

        /// `fromPageIndex` ページ目から `toPageIndex` ページ目へ、`progress` の割合だけめくった途中の画面。
        /// 横書きは次のページが右から、縦書きは左から入る (めくる形の本文 `pagedReader` と同じ向き)。
        /// - Parameters:
        ///   - fromPageIndex: めくる前のページの位置
        ///   - toPageIndex: めくった後のページの位置
        ///   - progress: めくった割合 (0 から 1)
        private func pageTurn(fromPageIndex: Int, toPageIndex: Int, progress: Double) -> some View {
            GeometryReader { geometry in
                // 次のページが入ってくる向き。横書きは右から (前のページは左へ出る)、縦書きは左から
                let direction: CGFloat = look.layout.writingDirection == .vertical ? 1 : -1
                ZStack {
                    pageText(pageIndex: fromPageIndex)
                        .offset(x: direction * geometry.size.width * progress)
                    pageText(pageIndex: toPageIndex)
                        .offset(x: direction * geometry.size.width * (progress - 1))
                }
                .background(backgroundColor)
            }
            .ignoresSafeArea(edges: .horizontal)
        }

        /// スクロールの形の本文。全部のページの行を 1 つの縦の並びにする。
        private var scrollingReader: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: look.fontSize * 0.8) {
                    ForEach(Array(book.pageMarkups.joined(separator: "\n").split(separator: "\n").enumerated()), id: \.offset) { _, markupLine in
                        Text(sampleReadingAppDisplayLine(markupLine: String(markupLine), look: look))
                            // 行の間の広さは、めくる形の見た目 (`sampleReadingAppAttributedPage`) と同じ割合。
                            .lineSpacing(look.fontSize * 0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(sampleReadingTextInsets)
            }
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: SampleReadingScrollGeometry.self) { geometry in
                SampleReadingScrollGeometry(
                    screenHeight: geometry.containerSize.height, maxScrollOffset: max(0, geometry.contentSize.height - geometry.containerSize.height)
                )
            } action: { _, newScrollGeometry in
                scrollGeometry = newScrollGeometry
            }
            .contentShape(Rectangle())
            .onTapGesture {
                toggleMenu()
            }
            .accessibilityIdentifier("sample_reading_app_look_scroll")
        }

        /// 台本を再生しない時に、読書アプリのメニューを出す・消す。台本を再生する時は、台本が表示を決めるため何もしない。
        private func toggleMenu() {
            guard recording == nil else { return }
            overlay = overlay == .readingAppMenu ? nil : .readingAppMenu
        }

        /// 台本 `recording` の歩を順に出す。最後の歩を出し終えたら、録画を止める合図を書き、しばらくしてから閉じるボタンを出す。
        /// スクロールの歩のうち、飛ばす歩 (`sampleReadingScenarioSkipsScrollStep`) は出さない。
        /// 画面が閉じられてタスクが取り消された時は、そこで止める。
        private func playScenario(recording: SampleReadingScenarioRecording) async {
            guard (try? await Task.sleep(for: .seconds(leadInSeconds))) != nil else { return }
            var hasReachedScrollEnd = false
            for step in recording.steps {
                if sampleReadingScenarioSkipsScrollStep(
                    step: step, hasReachedScrollEnd: hasReachedScrollEnd, screenHeight: scrollGeometry.screenHeight, maxScrollOffset: scrollGeometry.maxScrollOffset
                ) {
                    continue
                }
                // 0.35 秒は、電子書籍のアプリのページをめくる動きに近い長さで、0.4 秒ずつ続けてめくる歩 (`sampleReadingScenarioSteps`) の中で動きが終わる長さ。
                withAnimation(.easeInOut(duration: 0.35)) {
                    showScenarioStep(step: step)
                }
                if case .scroll(let screens) = step.scene, scrollGeometry.screenHeight > 0 {
                    hasReachedScrollEnd = screens * scrollGeometry.screenHeight >= scrollGeometry.maxScrollOffset
                }
                guard (try? await Task.sleep(for: .seconds(step.seconds))) != nil else { return }
            }
            sampleReadingLogger.notice("sample reading stayed on last page \(recording.recordingName, privacy: .public)")
            // 2 秒待ってから閉じるボタンを出すのは、録画の workflow が合図を読んで録画を止める (0.5 秒ごとにログを見る) までに、ボタンを録画に入れないため。
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            if let onScenarioFinished {
                onScenarioFinished()
            } else {
                isScenarioFinished = true
            }
        }

        /// 台本の歩 `step` の場面と表示を出す。スクロールの送る量は、画面の高さを掛けて点に直し、送れる量の最大で止める。
        private func showScenarioStep(step: SampleReadingScenarioStep) {
            scene = step.scene
            overlay = step.overlay
            switch step.scene {
            case .page(let index):
                pageIndex = index
            case .pageTurn(let from, _, _):
                pageIndex = from
            case .scroll(let screens):
                scrollPosition.scrollTo(y: min(screens * scrollGeometry.screenHeight, scrollGeometry.maxScrollOffset))
            case .scrollEnd:
                scrollPosition.scrollTo(edge: .bottom)
            case .doquizBook, .screenRecordingPrompt, .homeScreen, .library, .doquizReturn:
                break
            }
        }
    }

    /// 台本 `recordings` を続けて再生する画面。1 本を再生し終えるたびに次の台本の画面に替え、最後まで再生し終えると閉じるボタンを出す。
    ///
    /// 録画の workflow が、台本ごとの合図のログで 1 本ずつ録画するため、UI テストは並べ方ごとにこの画面を 1 回開くだけでよい
    /// (UI テストから台本のボタンを 1 つずつ探して押すと、設定の一覧の画面の外にあるボタンを送って探す時間が台本の数だけかかるため)。
    struct SampleReadingScenarioSequenceView: View {
        /// 続けて再生する台本。読む順。
        let recordings: [SampleReadingScenarioRecording]
        /// 再生している台本の位置。全部を再生し終えると `recordings` の数。
        @State private var recordingIndex = 0
        /// 画面を閉じる操作。
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            if recordingIndex < recordings.count {
                SampleReadingAppLookView(
                    look: recordings[recordingIndex].look,
                    book: recordings[recordingIndex].book,
                    recording: recordings[recordingIndex],
                    onScenarioFinished: { recordingIndex += 1 },
                    // 最初の台本だけ 8 秒足す。job で最初の録画は、合図から録画が始まるまでが約 8 秒遅れ (2 本目以降は 2〜3 秒)、
                    // 台本の最初の 10 秒ほどが録画に入らなかったため (run 47489454404 の Recording started の時刻と台本の長さの差)
                    leadInSeconds: recordingIndex == 0 ? 8 : 0
                )
                // 台本ごとに画面の状態 (場面・ページ・スクロールの位置) を作り直すため
                .id(recordingIndex)
            } else {
                Button {
                    dismiss()
                } label: {
                    Text(verbatim: "閉じる")
                }
                .accessibilityIdentifier("sample_reading_scenario_close")
            }
        }
    }

    /// 見本の本の記法の 1 行 `markupLine` を、スクロールの形の見た目で描く文にして返す (めくる形の `sampleReadingAppAttributedPage` と同じ字と大きさ)。
    func sampleReadingAppDisplayLine(markupLine: String, look: SampleReadingAppLook) -> AttributedString {
        let line = sampleReadingAppBookLine(markupLine: markupLine)
        let fontSize = look.fontSize * sampleReadingAppFontScale(lineKind: line.kind)
        var displayLine = AttributedString()
        for (segmentIndex, segment) in line.text.components(separatedBy: "**").enumerated() {
            var displaySegment = AttributedString(segment)
            displaySegment.font = Font.custom(
                sampleReadingAppFontName(typeface: look.typeface, lineKind: line.kind, segmentIndex: segmentIndex), fixedSize: fontSize
            )
            displaySegment.foregroundColor = Color(cgColor: look.theme.textColor)
            displayLine.append(displaySegment)
        }
        return displayLine
    }

    /// doquiz の本の画面 (`isReturning` が false) と、読書を終えて doquiz に戻った画面 (true) に似た画面。doquiz の実際の画面ではなく、形だけを似せた画面。
    struct SampleReadingDoquizMockView: View {
        /// 読んでいる本の名前。
        let bookTitle: String
        /// 読書を終えて戻った画面か。
        let isReturning: Bool

        var body: some View {
            ZStack {
                Color.white.ignoresSafeArea()
                VStack(spacing: 24) {
                    Text(verbatim: bookTitle)
                        .font(.title2.bold())
                    if isReturning {
                        Text(verbatim: sampleReadingDoquizReturnLines[0])
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                        ProgressView()
                        Text(verbatim: sampleReadingDoquizReturnLines[1])
                            .font(.subheadline)
                    } else {
                        Text(verbatim: sampleReadingDoquizBookLines[0])
                            .font(.subheadline)
                        Text(verbatim: sampleReadingDoquizBookLines[1])
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color(red: 0.1, green: 0.4, blue: 0.3), in: RoundedRectangle(cornerRadius: 12))
                        Text(verbatim: sampleReadingDoquizBookLines[2])
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.1))
                .padding(32)
            }
        }
    }

    /// iOS の画面収録の案内に似た表示。doquiz の本の画面を暗くして、下に案内の板を出す。
    struct SampleReadingScreenRecordingPromptMockView: View {
        var body: some View {
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.4).ignoresSafeArea()
                VStack(spacing: 16) {
                    Text(verbatim: sampleReadingScreenRecordingPromptLines[0])
                        .font(.headline)
                    HStack {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color(red: 0.1, green: 0.4, blue: 0.3))
                            .frame(width: 32, height: 32)
                        Text(verbatim: sampleReadingScreenRecordingPromptLines[1])
                        Spacer()
                        Image(systemName: "checkmark")
                    }
                    Text(verbatim: sampleReadingScreenRecordingPromptLines[2])
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.white.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                    Text(verbatim: sampleReadingScreenRecordingPromptLines[3])
                        .font(.footnote)
                }
                .foregroundStyle(.white)
                .padding(24)
                .background(Color(white: 0.15), in: RoundedRectangle(cornerRadius: 28))
                .padding(8)
            }
        }
    }

    /// ホーム画面に似た画面。色の付いた角の丸い四角とアプリの名前を並べる。ほかの会社のアイコンは使わない。
    struct SampleReadingHomeScreenMockView: View {
        var body: some View {
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.2, green: 0.3, blue: 0.6), Color(red: 0.5, green: 0.3, blue: 0.5)], startPoint: .top, endPoint: .bottom
                )
                .ignoresSafeArea()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 24) {
                    ForEach(sampleReadingHomeScreenAppNames.indices, id: \.self) { index in
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 14)
                                // 色相をアプリごとにずらして、アイコンの並びらしく見せる
                                .fill(Color(hue: Double(index) / Double(sampleReadingHomeScreenAppNames.count), saturation: 0.5, brightness: 0.9))
                                .frame(width: 60, height: 60)
                            Text(verbatim: sampleReadingHomeScreenAppNames[index])
                                .font(.caption)
                                .foregroundStyle(.white)
                        }
                    }
                }
                // 上の余白は、通知に似た表示 (上端に出る) とアプリの並びを重ねないため
                .padding(.top, 140)
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    /// 読書アプリの本の一覧に似た画面。見本の本 (`sampleReadingAppBooks`) を並べる。
    struct SampleReadingLibraryMockView: View {
        var body: some View {
            ZStack {
                Color.white.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: sampleReadingLibraryHeaderLines[0])
                        .font(.largeTitle.bold())
                    Text(verbatim: sampleReadingLibraryHeaderLines[1])
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ForEach(Array(zip(sampleReadingAppBooks, sampleReadingLibraryProgressTexts).enumerated()), id: \.offset) { index, bookAndProgress in
                        HStack(spacing: 16) {
                            RoundedRectangle(cornerRadius: 4)
                                // 本ごとに表紙の色を変えて、本の並びらしく見せる
                                .fill(Color(hue: 0.08 + Double(index) * 0.45, saturation: 0.5, brightness: 0.8))
                                .frame(width: 56, height: 80)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: bookAndProgress.0.title).font(.headline)
                                Text(verbatim: bookAndProgress.1).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                }
                .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.1))
                .padding(24)
                // 上の余白は、通知に似た表示 (上端に出る) と画面の題を重ねないため
                .padding(.top, 80)
            }
        }
    }

    /// 読書アプリのメニューに似た表示 (触ると上下に出るバーと進み具合)。ほかの会社の読書アプリの名前・ロゴ・見た目は写さない。
    struct SampleReadingAppMenuOverlay: View {
        /// 読んでいる本の名前。
        let bookTitle: String
        /// 読み進めた割合 (0 から 1)。
        let progress: Double
        /// 閉じるボタンを押した時の操作。
        let close: () -> Void

        var body: some View {
            VStack(spacing: 0) {
                HStack {
                    Button(action: close) {
                        Image(systemName: "xmark")
                    }
                    .accessibilityLabel(Text(verbatim: "閉じる"))
                    .accessibilityIdentifier("sample_reading_look_close")
                    Text(verbatim: sampleReadingReadingAppMenuLines[0])
                    Spacer()
                    Text(verbatim: bookTitle).font(.headline)
                    Spacer()
                    Text(verbatim: sampleReadingReadingAppMenuLines[1])
                    Text(verbatim: sampleReadingReadingAppMenuLines[2])
                }
                .padding()
                .background(.bar)
                Spacer()
                VStack(spacing: 8) {
                    ProgressView(value: progress)
                    HStack {
                        Text(verbatim: sampleReadingReadingAppMenuLines[3])
                        Spacer()
                        Text(verbatim: sampleReadingReadingAppMenuLines[4])
                    }
                    .font(.footnote)
                    HStack {
                        ForEach(sampleReadingReadingAppMenuLines.dropFirst(5), id: \.self) { menuName in
                            Text(verbatim: menuName).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding()
                .background(.bar)
            }
        }
    }

    /// 語を長押しした時の辞書の表示に似た板。本文の下の方に重ねる。
    struct SampleReadingDictionaryOverlay: View {
        var body: some View {
            VStack {
                Spacer()
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: sampleReadingDictionaryLines[0]).font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: sampleReadingDictionaryLines[1]).font(.headline)
                    Text(verbatim: sampleReadingDictionaryLines[2]).font(.subheadline)
                    Text(verbatim: sampleReadingDictionaryLines[3]).font(.footnote).foregroundStyle(.blue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                // 下の余白は、下端の帯 (ページ番号) に板を重ねないため
                .padding(.horizontal, 16)
                .padding(.bottom, 120)
            }
        }
    }

    /// 文を選んだ時のハイライトのメニューに似た帯。本文の真ん中の辺りに重ねる。
    struct SampleReadingHighlightMenuOverlay: View {
        var body: some View {
            HStack(spacing: 0) {
                ForEach(sampleReadingHighlightMenuLines, id: \.self) { menuName in
                    Text(verbatim: menuName)
                        .font(.footnote)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
            }
            .foregroundStyle(.white)
            .background(Color(white: 0.2), in: RoundedRectangle(cornerRadius: 10))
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
#endif
