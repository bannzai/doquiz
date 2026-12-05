#if DEBUG
    import SwiftUI

    /// 開発者メニューから開く、読書アプリを模倣した見た目の画面の、見た目と開き方。
    struct SampleReadingAppLookPresentation: Identifiable {
        /// 見た目。
        let look: SampleReadingAppLook
        /// 台本 (`sampleReadingScenarioSteps`) を自動で再生するか。false の時は、触ってめくる・スクロールして読む。
        let playsScenario: Bool

        /// 見た目と開き方の組で見分ける (`fullScreenCover(item:)` に渡すため)。
        var id: String {
            "\(look.rawValue)-\(playsScenario)"
        }
    }

    /// 読書アプリを模倣した見た目 `look` で、見本のビジネス書 (`sampleReadingBusinessPageMarkups`) を読む画面。
    ///
    /// 台本を再生する時は、台本の歩 (`sampleReadingScenarioSteps`) を順に出し、doquiz と読書アプリの間を移る画面と、
    /// 速くめくる・戻る・スクロールする・メニューや辞書を出す動きを、アプリの中のアニメーションで写す。
    /// UI テストの払う操作ではなく、アプリの中で動かすのは、1 ページ 1 秒未満で続けてめくる速さとスクロールの量を、録画ごとに同じにするため。
    /// 録画の workflow (`.github/workflows/sample-reading-recording.yml`) は、既存の見本の読書の画面と同じ合図のログで録画を始め、止める。
    /// 台本を再生しない時は、横に払ってめくる (縦書きは右へ払って進む)・縦にスクロールする・触るとメニューが出る、読書アプリの操作で読む。
    struct SampleReadingAppLookView: View {
        /// 見た目。
        let look: SampleReadingAppLook
        /// 台本を自動で再生するか。
        let playsScenario: Bool
        /// 出している場面。
        @State private var scene: SampleReadingScenarioScene
        /// 場面に重ねている表示。無い時は nil。
        @State private var overlay: SampleReadingScenarioOverlay?
        /// めくる形の見た目で開いているページの位置。
        @State private var pageIndex = 0
        /// スクロールの形の見た目で送った位置。
        @State private var scrollPosition = ScrollPosition(edge: .top)
        /// スクロールの形の見た目の、画面の高さと、送れる量の最大 (本文の高さから画面の高さを引いた値)。台本の送る量を点に直すために持つ。
        @State private var scrollGeometry: [CGFloat] = [0, 0]
        /// 台本を最後まで再生し終えたか。終えると閉じるボタンを出す。
        @State private var isScenarioFinished = false
        /// 画面を閉じる操作。
        @Environment(\.dismiss) private var dismiss

        // 場面と表示の初期値を、台本を再生するかで変えるため (再生する時は台本の最初の歩、読む時は読書の画面の始め) に init を書く。
        /// - Parameters:
        ///   - look: 見た目
        ///   - playsScenario: 台本を自動で再生するか
        init(look: SampleReadingAppLook, playsScenario: Bool) {
            self.look = look
            self.playsScenario = playsScenario
            let firstStep = sampleReadingScenarioSteps(look: look)[0]
            _scene = State(initialValue: playsScenario ? firstStep.scene : (look == .scrolling ? .scroll(screens: 0) : .page(index: 0)))
            _overlay = State(initialValue: playsScenario ? firstStep.overlay : nil)
        }

        var body: some View {
            ZStack {
                switch scene {
                case .doquizBook:
                    SampleReadingDoquizMockView(isReturning: false)
                case .screenRecordingPrompt:
                    ZStack {
                        SampleReadingDoquizMockView(isReturning: false)
                        SampleReadingScreenRecordingPromptMockView()
                    }
                case .homeScreen:
                    SampleReadingHomeScreenMockView()
                case .library:
                    SampleReadingLibraryMockView()
                case .page, .scroll, .scrollEnd:
                    reader
                case .doquizReturn:
                    SampleReadingDoquizMockView(isReturning: true)
                }
                switch overlay {
                case .readingAppMenu:
                    SampleReadingAppMenuOverlay(progress: look == .scrolling ? 0.5 : Double(pageIndex + 1) / Double(sampleReadingBusinessPageMarkups.count)) {
                        dismiss()
                    }
                case .dictionary:
                    SampleReadingDictionaryOverlay()
                case .highlightMenu:
                    SampleReadingHighlightMenuOverlay()
                case .focusNotification:
                    SampleReadingFocusNotificationOverlay()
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
                if playsScenario {
                    // 合図の末尾を「scenario-<見た目>」にするのは、録画の workflow がこの末尾からファイルの名前を作るため
                    sampleReadingLogger.notice("sample reading opened \(look.recordingName, privacy: .public)")
                }
            }
            .task {
                if playsScenario {
                    await playScenario()
                }
            }
        }

        /// 読書の画面。背景の色・上端の本の名前・下端のページ番号と、見た目ごとの本文 (めくる形か、スクロールの形)。
        private var reader: some View {
            ZStack {
                Color(
                    red: look.backgroundColorComponents.red, green: look.backgroundColorComponents.green, blue: look.backgroundColorComponents.blue
                )
                .ignoresSafeArea()
                if look == .scrolling {
                    scrollingReader
                } else {
                    pagedReader
                }
                VStack {
                    // 上端の本の名前と下端のページ番号は、本文の抽出が上端と下端の帯 (`nonBodyBandHeight`) に置かれた行として扱う位置に出す
                    Text(verbatim: sampleReadingRunningHeadLines[0])
                        .font(.caption)
                        .padding(.top, 4)
                        .accessibilityIdentifier("sample_reading_app_look_running_head")
                    Spacer()
                    if look != .scrolling {
                        Text(verbatim: "\(pageIndex + 1) / \(sampleReadingBusinessPageMarkups.count)")
                            .font(.footnote)
                            .padding(.bottom, 8)
                            .accessibilityIdentifier("sample_reading_app_look_page_number")
                    }
                }
                .foregroundStyle(
                    Color(red: look.textColorComponents.red, green: look.textColorComponents.green, blue: look.textColorComponents.blue).opacity(0.6)
                )
                .allowsHitTesting(false)
            }
        }

        /// めくる形の本文。縦書きの見た目は右から左へ読み進めるため、次のページを左に置き、右へ払って進む。
        private var pagedReader: some View {
            TabView(selection: $pageIndex) {
                ForEach(sampleReadingBusinessPageMarkups.indices, id: \.self) { index in
                    SampleReadingPageText(
                        attributedPage: sampleReadingBusinessAttributedPage(pageMarkup: sampleReadingBusinessPageMarkups[index], look: look),
                        writingDirection: look.writingDirection
                    )
                    .padding(sampleReadingTextInsets)
                    .tag(index)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .environment(\.layoutDirection, look.writingDirection == .vertical ? .rightToLeft : .leftToRight)
            .contentShape(Rectangle())
            .onTapGesture {
                toggleMenu()
            }
            .accessibilityIdentifier("sample_reading_app_look_pages")
        }

        /// スクロールの形の本文。全部のページの行を 1 つの縦の並びにする。
        private var scrollingReader: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: look.fontSize * 0.8) {
                    ForEach(Array(sampleReadingBusinessPageMarkups.joined(separator: "\n").split(separator: "\n").enumerated()), id: \.offset) { _, markupLine in
                        Text(sampleReadingBusinessDisplayLine(markupLine: String(markupLine), look: look))
                            // 行の間の広さは、めくる形の見た目 (`sampleReadingBusinessAttributedPage`) と同じ割合。
                            .lineSpacing(look.fontSize * 0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(sampleReadingTextInsets)
            }
            .scrollPosition($scrollPosition)
            .onScrollGeometryChange(for: [CGFloat].self) { geometry in
                [geometry.containerSize.height, max(0, geometry.contentSize.height - geometry.containerSize.height)]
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
            guard !playsScenario else { return }
            overlay = overlay == .readingAppMenu ? nil : .readingAppMenu
        }

        /// 台本の歩を順に出す。最後の歩を出し終えたら、録画を止める合図を書き、しばらくしてから閉じるボタンを出す。
        /// 画面が閉じられてタスクが取り消された時は、そこで止める。
        private func playScenario() async {
            for step in sampleReadingScenarioSteps(look: look) {
                // 0.35 秒は、電子書籍のアプリのページをめくる動きに近い長さで、1 ページ 0.6 秒で続けてめくる歩 (`sampleReadingScenarioSteps`) の中で動きが終わる長さ。
                withAnimation(.easeInOut(duration: 0.35)) {
                    showScenarioStep(step: step)
                }
                guard (try? await Task.sleep(for: .seconds(step.seconds))) != nil else { return }
            }
            sampleReadingLogger.notice("sample reading stayed on last page \(look.recordingName, privacy: .public)")
            // 2 秒待ってから閉じるボタンを出すのは、録画の workflow が合図を読んで録画を止める (0.5 秒ごとにログを見る) までに、ボタンを録画に入れないため。
            guard (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            isScenarioFinished = true
        }

        /// 台本の歩 `step` の場面と表示を出す。スクロールの送る量は、画面の高さを掛けて点に直し、送れる量の最大で止める。
        private func showScenarioStep(step: SampleReadingScenarioStep) {
            scene = step.scene
            overlay = step.overlay
            switch step.scene {
            case .page(let index):
                pageIndex = index
            case .scroll(let screens):
                scrollPosition.scrollTo(y: min(screens * scrollGeometry[0], scrollGeometry[1]))
            case .scrollEnd:
                scrollPosition.scrollTo(edge: .bottom)
            case .doquizBook, .screenRecordingPrompt, .homeScreen, .library, .doquizReturn:
                break
            }
        }
    }

    /// 見本のビジネス書の記法の 1 行 `markupLine` を、スクロールの形の見た目で描く文にして返す (めくる形の `sampleReadingBusinessAttributedPage` と同じ字と大きさ)。
    func sampleReadingBusinessDisplayLine(markupLine: String, look: SampleReadingAppLook) -> AttributedString {
        let line = sampleReadingBusinessLine(markupLine: markupLine)
        let fontSize = look.fontSize * sampleReadingBusinessFontScale(lineKind: line.kind)
        var displayLine = AttributedString()
        for (segmentIndex, segment) in line.text.components(separatedBy: "**").enumerated() {
            var displaySegment = AttributedString(segment)
            displaySegment.font = Font.custom(sampleReadingBusinessFontName(lineKind: line.kind, segmentIndex: segmentIndex), fixedSize: fontSize)
            displaySegment.foregroundColor = Color(red: look.textColorComponents.red, green: look.textColorComponents.green, blue: look.textColorComponents.blue)
            displayLine.append(displaySegment)
        }
        return displayLine
    }

    /// doquiz の本の画面 (`isReturning` が false) と、読書を終えて doquiz に戻った画面 (true) に似た画面。doquiz の実際の画面ではなく、形だけを似せた画面。
    struct SampleReadingDoquizMockView: View {
        /// 読書を終えて戻った画面か。
        let isReturning: Bool

        var body: some View {
            ZStack {
                Color.white.ignoresSafeArea()
                VStack(spacing: 24) {
                    Text(verbatim: sampleReadingBusinessBook.title)
                        .font(.title2.bold())
                    if isReturning {
                        Text(verbatim: sampleReadingDoquizReturnLines[1])
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.gray.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
                        ProgressView()
                        Text(verbatim: sampleReadingDoquizReturnLines[2])
                            .font(.subheadline)
                    } else {
                        Text(verbatim: sampleReadingDoquizBookLines[1])
                            .font(.subheadline)
                        Text(verbatim: sampleReadingDoquizBookLines[2])
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color(red: 0.1, green: 0.4, blue: 0.3), in: RoundedRectangle(cornerRadius: 12))
                        Text(verbatim: sampleReadingDoquizBookLines[3])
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
                // 上の余白は、おやすみモードの通知に似た表示 (上端に出る) とアプリの並びを重ねないため
                .padding(.top, 120)
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    /// 読書アプリの本の一覧に似た画面。
    struct SampleReadingLibraryMockView: View {
        var body: some View {
            ZStack {
                Color.white.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: sampleReadingLibraryLines[0])
                        .font(.largeTitle.bold())
                    Text(verbatim: sampleReadingLibraryLines[1])
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    libraryRow(title: sampleReadingLibraryLines[2], subtitle: sampleReadingLibraryLines[3], progress: sampleReadingLibraryLines[4], coverHue: 0.08)
                    libraryRow(title: sampleReadingLibraryLines[5], subtitle: nil, progress: sampleReadingLibraryLines[6], coverHue: 0.55)
                    Spacer()
                }
                .foregroundStyle(Color(red: 0.1, green: 0.1, blue: 0.1))
                .padding(24)
            }
        }

        /// 本 1 冊の行。表紙に似た四角・本の名前・著者・進み具合。
        /// - Parameters:
        ///   - title: 本の名前
        ///   - subtitle: 著者。出さない時は nil
        ///   - progress: 進み具合の文
        ///   - coverHue: 表紙に似た四角の色相 (0 から 1)
        private func libraryRow(title: String, subtitle: String?, progress: String, coverHue: Double) -> some View {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(hue: coverHue, saturation: 0.5, brightness: 0.8))
                    .frame(width: 56, height: 80)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title).font(.headline)
                    if let subtitle {
                        Text(verbatim: subtitle).font(.footnote).foregroundStyle(.secondary)
                    }
                    Text(verbatim: progress).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// 読書アプリのメニューに似た表示 (触ると上下に出るバーと進み具合)。ほかの会社の読書アプリの名前・ロゴ・見た目は写さない。
    struct SampleReadingAppMenuOverlay: View {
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
                    Text(verbatim: sampleReadingReadingAppMenuLines[1]).font(.headline)
                    Spacer()
                    Text(verbatim: sampleReadingReadingAppMenuLines[2])
                    Text(verbatim: sampleReadingReadingAppMenuLines[3])
                }
                .padding()
                .background(.bar)
                Spacer()
                VStack(spacing: 8) {
                    ProgressView(value: progress)
                    HStack {
                        Text(verbatim: sampleReadingReadingAppMenuLines[4])
                        Spacer()
                        Text(verbatim: sampleReadingReadingAppMenuLines[5])
                    }
                    .font(.footnote)
                    HStack {
                        ForEach(sampleReadingReadingAppMenuLines.dropFirst(6), id: \.self) { menuName in
                            Text(verbatim: menuName).frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding()
                .background(.bar)
            }
            .accessibilityIdentifier("sample_reading_app_menu")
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
            .accessibilityIdentifier("sample_reading_dictionary")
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
            .accessibilityIdentifier("sample_reading_highlight_menu")
        }
    }

    /// iOS の集中モード (おやすみモード) の通知に似た表示 (上端に出る角の丸い帯)。
    struct SampleReadingFocusNotificationOverlay: View {
        var body: some View {
            VStack {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "moon.fill")
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(verbatim: sampleReadingFocusNotificationLines[0]).font(.subheadline.bold())
                            Spacer()
                            Text(verbatim: sampleReadingFocusNotificationLines[1]).font(.footnote).foregroundStyle(.secondary)
                        }
                        Text(verbatim: sampleReadingFocusNotificationLines[2]).font(.subheadline)
                    }
                }
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal, 8)
                Spacer()
            }
            .accessibilityIdentifier("sample_reading_focus_notification")
        }
    }
#endif
