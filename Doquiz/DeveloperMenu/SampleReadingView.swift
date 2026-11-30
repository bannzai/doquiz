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
    private let sampleReadingLogger = Logger(subsystem: "app.bannzai.doquiz", category: "sample-reading")

    /// 開発者メニューから開く、見本の読書の画面の設定。書き方の向き・ルビ・ページ番号を選んで、見本の本を読み始める。
    ///
    /// 電子書籍のアプリで起きること (縦書きと横書き・ルビ・横に送るページめくり・ページ番号・触ると出るメニュー) を、
    /// 正解の本文が分かっている見本の本で再現し、その画面の録画から問いまでを通しで確かめるために使う (`runSampleReadingPipeline`)。
    /// ほかの会社の読書アプリの名前・ロゴ・見た目は写さない。
    struct SampleReadingSettingsView: View {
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
                    Text(verbatim: sampleReadingBookTitle)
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
            }
            .navigationTitle(Text(verbatim: "見本の読書の画面"))
            .fullScreenCover(isPresented: $isReading) {
                SampleReadingView(writingDirection: writingDirection, showsRuby: showsRuby, showsPageNumber: showsPageNumber)
            }
        }
    }

    /// 見本の本を、電子書籍のアプリのようにページをめくって読む画面。
    ///
    /// 本文の外に文字を出さない (ページ番号は、本文の抽出が本文でない行として除く下端の帯に置く。`isNonBodyLine`)。
    /// メニュー (本の名前と閉じるボタン) は、ページを触った時だけ出す。
    struct SampleReadingView: View {
        /// 書き方の向き。
        let writingDirection: SampleReadingWritingDirection
        /// ルビを付けるか。
        let showsRuby: Bool
        /// 下端にページ番号を出すか。
        let showsPageNumber: Bool
        /// 開いているページの `sampleReadingPageMarkups` の中の位置。
        @State private var pageIndex = 0
        /// メニューを出しているか。開いた時は出さない (電子書籍のアプリと同じく、本文だけの画面から読み始めるため)。
        @State private var showsMenu = false
        /// 画面を閉じる操作。
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            ZStack {
                // 白より少し黄みのある紙の色。電子書籍のアプリの初期の背景に近い色にしている。
                Color(red: 0.98, green: 0.97, blue: 0.94).ignoresSafeArea()
                TabView(selection: $pageIndex) {
                    ForEach(sampleReadingPageMarkups.indices, id: \.self) { index in
                        SampleReadingPageText(
                            attributedPage: sampleReadingAttributedPage(
                                pageMarkup: sampleReadingPageMarkups[index],
                                writingDirection: writingDirection,
                                showsRuby: showsRuby
                            ),
                            writingDirection: writingDirection
                        )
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
                            Text(verbatim: sampleReadingBookTitle)
                                .font(.headline)
                            Spacer()
                        }
                        .padding()
                        .background(.bar)
                    }
                    Spacer()
                    if showsPageNumber {
                        Text(verbatim: "\(pageIndex + 1) / \(sampleReadingPageMarkups.count)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            // 8pt は、ページ番号を安全な領域の下端の近くに置き、本文の枠の下の余白 (`sampleReadingTextInsets` の 64pt) の中に収めて、
                            // 本文の抽出が本文でない行として除く下端の帯に入れるため。
                            .padding(.bottom, 8)
                            .accessibilityIdentifier("sample_reading_page_number")
                    }
                }
            }
            .onAppear {
                sampleReadingLogger.notice("sample reading opened")
            }
            .task(id: pageIndex) {
                guard pageIndex == sampleReadingPageMarkups.count - 1 else { return }
                // 3 秒は、録画の workflow が止める前に、最後のページが落ち着いた画面が録画に書かれるのを待つ長さ
                // (めくりの動きは 0.5 秒ほどで終わる。https://github.com/bannzai/doquiz/actions/runs/46373103229 の録画で実測)。
                // ページを戻すと task が取り消され、合図を書かない。
                guard (try? await Task.sleep(for: .seconds(3))) != nil else { return }
                sampleReadingLogger.notice("sample reading stayed on last page")
            }
        }
    }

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

        /// view の枠いっぱいに本文を描く。枠に収まらない文は描かない (見本の本文は収まる量にしている。`sampleReadingPageMarkups`)。
        override func draw(_ rect: CGRect) {
            guard let context = UIGraphicsGetCurrentContext() else { return }
            // Core Text は左下を原点に描くため、UIKit の左上を原点にした座標を上下に反転してから描く。
            context.textMatrix = .identity
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            CTFrameDraw(sampleReadingFrame(attributedPage: attributedPage, writingDirection: writingDirection, size: bounds.size), context)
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
