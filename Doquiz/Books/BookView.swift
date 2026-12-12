import SwiftData
import SwiftUI

/// 本の画面。一覧で選んだ本の名前、読書の回数と最後に読んだ時期、その本の出題の設定への入口、履歴への入口、「読書を始める」を出す。
/// 端末内のモデルが使えない間は、クイズを出せないことと理由の案内を出し、「読書を始める」を押せなくする。
///
/// 「読書を始める」から「読書を終える」までの読書を動かす。初めて読書を始める時だけ同意の説明を出し、
/// 取り込みが始まると読書中の画面を上に出して、終えるとこの画面に戻る。
struct BookView: View {
    /// 一覧で選んだ本。
    let book: Book
    /// 読書の記録とページを保存する、アプリの保存先の context。
    @Environment(\.modelContext) private var modelContext
    /// この画面を閉じて本の一覧に戻る操作。履歴で本を消した後に使う。
    @Environment(\.dismiss) private var dismiss
    /// アプリの前面・背面の状態。doquiz が背面にあるか (`isDoquizInBackground`) を決めるのに使う。
    @Environment(\.scenePhase) private var scenePhase
    /// 端末内のモデルが使えない時の案内の文。使える時は nil。nil でない間は「読書を始める」を押せなくする
    /// (クイズを作れないのに画面を取り込んで本文を保存することを避けるため)。
    @Environment(\.quizUnavailableGuide) private var quizUnavailableGuide
    /// 画面の取り込みの同意の説明に同意済みか。
    /// 既定を false にしているのは、同意の説明をまだ見ていない利用者に、初めての読書の前に説明を出すため。
    @AppStorage(hasAgreedToScreenCaptureKey) private var hasAgreedToScreenCapture = false
    #if DEBUG
        /// 開発者メニューで、読書を偽の取り込みと偽の本文の抽出に切り替えているか。
        /// 既定を false にしているのは、切り替えていない開発用のビルドでは実物を使うため。
        @AppStorage(developerMenuUsesFakeReadingKey) private var usesFakeReading = false
        /// 開発者メニューで、偽の取り込みを途中で止めるようにしているか。
        /// 既定を false にしているのは、切り替えていない時の偽の取り込みを「読書を終える」まで続けるため。
        @AppStorage(developerMenuInterruptsFakeReadingKey) private var interruptsFakeReading = false
        /// 開発者メニューで、読書を終えた後のクイズを偽のクイズに切り替えている時の動き。値が無い時は実物でクイズを作る。
        @AppStorage(developerMenuFakeQuizBehaviorKey) private var fakeQuizBehavior: DeveloperMenuFakeQuizBehavior?
        /// 開発者メニューで選んだ、問いを作る時の入力。値が無い時の扱いは `quizGenerationSelection`。
        @AppStorage(developerMenuQuizGenerationInputKey) private var storedQuizGenerationInput: QuizGenerationInput?
        /// 開発者メニューで選んだ、問いを作るモデル。値が無い時の扱いは `quizGenerationSelection`。
        @AppStorage(developerMenuQuizGenerationModelKey) private var storedQuizGenerationModel: QuizGenerationModel?
        /// 開発者メニューで選んだ、問いを作るモデルへの指示の文の候補。値が無い時の扱いは `promptCandidateSelection`。
        @AppStorage(developerMenuQuestionPromptCandidateKey) private var storedQuestionPromptCandidate: QuestionPromptCandidate?
        /// 開発者メニューで選んだ、答えを判定するモデルへの指示の文の候補。値が無い時の扱いは `promptCandidateSelection`。
        @AppStorage(developerMenuJudgementPromptCandidateKey) private var storedJudgementPromptCandidate: JudgementPromptCandidate?
        /// 開発者メニューで保存した、問いを作るモデルの API キーの保存先。OpenAI か Gemini を選んだ時に、問いを作る前にキーを読む。
        @Environment(QuizModelAPIKeyStore.self) private var quizModelAPIKeyStore
    #endif
    /// 続いている読書のページの画像。読んだ順で、保存したページと同じ数・同じ順。問いを作る時の入力がページの画像の時だけ持つ。
    /// メモリの中にだけ置き、保存データに書かない (取り込んだ画面の画像を保存しない決まり。`documents/DIRECTION.md`「決めたこと」の 2026-11-18 の行)。
    /// 読書を始める時と、読書中の画面とクイズの画面を閉じた時に空にする。
    @State private var currentReadingPageImages: [CGImage] = []
    /// 読書を始めるかを決める時と、無料の回数を使い切った時の購入の画面で使う、購入の境界の作り方。
    /// `let` にしているのは、`var` にすると画面の memberwise initializer がこの private な値を引数に持ち、initializer が private になって他の画面から作れなくなるため
    /// (CodeQL のビルド https://github.com/bannzai/doquiz/actions/runs/44919831595 で「BookView initializer is inaccessible due to private protection level」になった)。
    private let purchaseServiceSource = PurchaseServiceSource()
    /// これまでに無料で始めた読書の回数。購入もトライアルもしていない状態で読書が始まった時に 1 増やす。
    @Environment(FreeReadingStartCount.self) private var freeReadingStartCount
    /// 無料の回数を使い切った利用者が「読書を始める」を押した時に出している購入の画面。出していない間は nil。
    @State private var presentedPurchase: PresentedPurchase?
    /// 無料の回数を使い切って出した購入の画面が使った購入の境界と、その境界を作った時の作り方の種類 (`PurchaseServiceSource.kindID`)。
    /// 画面を閉じた時は、この境界の購入の状態で案内を消すかを決める。次に「読書を始める」を押した時も、作り方が変わっていなければこの境界で決める
    /// (購入の画面で購入した結果を、購入した境界から読むため。偽の購入は、境界ごとに購入の状態を覚えている。ホームの確かめ直しと同じ)。
    /// `presentedPurchase` と別に持つのは、画面を閉じた時の処理が呼ばれる時には `presentedPurchase` が nil に戻っているため。
    @State private var purchaseSheetPurchaseService: (kindID: String, purchaseService: any PurchaseService)?
    /// 購入の画面を閉じた後に、まだ案内を消すかを決めていないか。閉じた時の処理を 1 回だけにするために持つ。
    @State private var isCheckingPurchaseAfterPurchaseSheet = false
    /// 出題の設定の画面を出しているか。
    @State private var isEditingQuestionSettings = false
    /// 履歴の画面を出しているか。
    @State private var isShowingHistory = false
    /// 履歴の画面で本を消したか。消した後は、この画面を閉じ終わるまでの間に消した本の値を読まないよう、中身を出さない。
    @State private var isBookDeleted = false
    /// 同意の説明を出しているか。
    @State private var isShowingScreenCaptureConsent = false
    /// 取り込みを始めている途中か (画面共有の選択画面を出している間など)。
    @State private var isStartingReading = false
    /// 読書を終えている途中か。
    @State private var isFinishingReading = false
    /// 続いている読書の記録か、クイズを出している読書の記録。読書中でもクイズ中でもなければ nil。
    /// nil でない間、読書中の画面かクイズの画面を、この画面の上に出す。
    @State private var readingSession: ReadingSession?
    /// 上に出す画面を、読書中の画面からクイズの画面に切り替えたか。「読書を終える」で読書を終えられた時に true にし、次の読書を始める時に false に戻す
    /// (クイズを終えた時に戻すと、閉じている途中の画面が読書中の画面に変わって見えるため)。
    @State private var isShowingQuiz = false
    /// 続いている読書の取り込み。読書中でなければ nil。
    @State private var screenCapture: (any ScreenCapture)?
    /// 続いている読書の、ページを足す処理を動かしているタスク。読書中でなければ nil。
    @State private var pageSaving: Task<Void, any Error>?
    /// 続いている読書の画面を動画に残す書き手。フィードバックの動画を残さない読書 (`recordsFeedbackVideo` が false) と、読書中でない時は nil。
    @State private var feedbackVideoRecorder: FeedbackVideoRecorder?
    /// 開発者メニューで、フィードバックの機能を ON にしているか。読書を始める時に読み、読書の途中で切り替えても、その読書の動画は始めた時の値で決める。
    /// 既定を false にした理由は `FeedbackButton.isFeedbackEnabled`。
    @AppStorage(feedbackEnabledKey) private var isFeedbackEnabled = false
    /// このアプリの配り方。
    @Environment(\.appDistribution) private var appDistribution
    /// フィードバックの動画を置くディレクトリ。
    @Environment(\.feedbackRecordingsDirectoryURL) private var feedbackRecordingsDirectoryURL
    /// doquiz が背面にあるか (`ScenePhase.background`)。読書中に取り込んだ画面に doquiz が出ているかを決める (`capturedImagesShownOutsideDoquiz`)。
    /// 背面は画面に出ていない状態、inactive は前面にあるが操作を止めている状態 (出典: https://developer.apple.com/documentation/swiftui/scenephase )。
    /// 画面共有の選択画面や iOS の案内が doquiz の上に出ている間に inactive のまま background にならないことと、読書アプリへ切り替えた時に background になる時刻は、実機で確かめていない。
    /// false で始めるのは、読書を始める時は doquiz が前面にあるため。
    @State private var isDoquizInBackground = false
    /// 読書を始められなかった時・途中で止まった時・終える時に保存できなかった時の案内。案内することが無ければ nil。
    @State private var readingGuide: String?

    var body: some View {
        ScrollView {
            if !isBookDeleted {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: book.title)
                            .font(.title.bold())
                            .foregroundStyle(doquizTextColor)
                            .accessibilityIdentifier("book_title")
                        Text(verbatim: bookReadingSummary(book: book, currentDateTime: Date()))
                            .font(.subheadline)
                            .foregroundStyle(doquizSecondaryTextColor)
                            .accessibilityIdentifier("book_reading_summary")
                    }
                    Button {
                        isEditingQuestionSettings = true
                    } label: {
                        Text(verbatim: "出題の設定を変える")
                            .font(.headline)
                            .foregroundStyle(doquizAccentColor)
                            .frame(maxWidth: .infinity, minHeight: doquizLargeButtonMinHeight)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(doquizAccentColor, lineWidth: 1.5))
                    }
                    .accessibilityIdentifier("question_settings_entrance")
                    Button {
                        isShowingHistory = true
                    } label: {
                        Text(verbatim: "この本の履歴を見る")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(doquizAccentColor)
                            .frame(minHeight: doquizTextButtonMinHeight)
                    }
                    // 読書を始めている途中に履歴で本を消すと、消した本の読書が始まるため、その間は押せなくする。
                    .disabled(isStartingReading)
                    .accessibilityIdentifier("history_entrance")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                if let readingGuide {
                    Text(verbatim: readingGuide)
                        .font(.footnote)
                        .foregroundStyle(doquizCapturingColor)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("reading_guide")
                }
                if let quizUnavailableGuide {
                    QuizUnavailableGuidePanel(guide: quizUnavailableGuide)
                } else {
                    Text(verbatim: "次の画面で画面全体を選ぶと取り込みが始まります")
                        .font(.footnote)
                        .foregroundStyle(doquizSecondaryTextColor)
                }
                Button {
                    if hasAgreedToScreenCapture {
                        beginReading()
                    } else {
                        isShowingScreenCaptureConsent = true
                    }
                } label: {
                    Text(verbatim: "読書を始める")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: doquizLargeButtonMinHeight)
                        .background(doquizAccentColor, in: RoundedRectangle(cornerRadius: 12))
                }
                // 履歴で本を消した後は、この画面が閉じ終わるまでの間に、消した本の読書を始めないようにする。
                .disabled(isStartingReading || isBookDeleted || quizUnavailableGuide != nil)
                // 押せないことが色でも分かるよう、端末内のモデルが使えない間はボタンを薄くする。
                .opacity(quizUnavailableGuide == nil ? 1 : 0.4)
                .accessibilityIdentifier("reading_start")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(doquizBackgroundColor)
        }
        .background(doquizBackgroundColor)
        .navigationBarTitleDisplayMode(.inline)
        // 取り込みを始めている途中にこの画面を離れると、始まった取り込みを止める画面が無くなるため、始まるか始められないと分かるまで戻れなくする。
        .navigationBarBackButtonHidden(isStartingReading)
        .sheet(isPresented: $isEditingQuestionSettings) {
            QuestionSettingsView(book: book)
        }
        // 同意した時は、説明の sheet が閉じ切ってから取り込みを始める (閉じている途中に画面共有の選択画面を重ねないため)。
        .sheet(
            isPresented: $isShowingScreenCaptureConsent,
            onDismiss: {
                if hasAgreedToScreenCapture {
                    beginReading()
                }
            },
            content: {
                ScreenCaptureConsentView(
                    agree: {
                        hasAgreedToScreenCapture = true
                        isShowingScreenCaptureConsent = false
                    },
                    cancel: {
                        isShowingScreenCaptureConsent = false
                    }
                )
            }
        )
        // 本を消した時は、履歴が閉じ切ってからこの画面を閉じる (閉じている途中の覆いの下で、画面を戻さないため)。
        .fullScreenCover(
            isPresented: $isShowingHistory,
            onDismiss: {
                if isBookDeleted {
                    dismiss()
                }
            },
            content: {
                if !isBookDeleted {
                    HistoryView(
                        book: book,
                        makeQuizEngine: makeQuizEngineForReading,
                        close: {
                            isShowingHistory = false
                        },
                        leaveDeletedBook: {
                            isBookDeleted = true
                            isShowingHistory = false
                        }
                    )
                }
            }
        )
        // 同意の説明を出している間に端末内のモデルが使えなくなった時は、説明を閉じる。同意されていないまま閉じるため、読書は始まらない。
        // 同意の説明を閉じた時の処理の中で使えるかを確かめる形にしていないのは、その形では同意の後に読書が始まることを
        // UI テストで確かめたため (https://github.com/bannzai/doquiz/actions/runs/44525376320)。
        .onChange(of: quizUnavailableGuide) {
            if quizUnavailableGuide != nil {
                isShowingScreenCaptureConsent = false
            }
        }
        // 無料の回数を使い切った時に出す購入の画面。閉じた時に、購入が済んでいれば使い切ったことの案内を消す。
        .sheet(
            item: $presentedPurchase,
            onDismiss: {
                clearFreeReadingsUsedUpGuideAfterPurchase()
            },
            content: { presentedPurchase in
                PurchaseView(purchaseService: presentedPurchase.purchaseService)
            }
        )
        .onChange(of: scenePhase, initial: true) {
            isDoquizInBackground = scenePhase == .background
        }
        // 読書中の画面とクイズの画面を閉じた時 (クイズを終えた・取り込みが途中で止まった・読書を終える保存に失敗した) に、ページの画像を捨てる。
        .onChange(of: readingSession == nil) {
            if readingSession == nil {
                currentReadingPageImages = []
            }
        }
        // 読書中の画面とクイズの画面を同じ覆いの中で切り替える (覆いを閉じてから別の覆いを出すと、間に本の画面が見えるため)。
        .fullScreenCover(item: $readingSession) { readingSession in
            ReadingAndQuizView(
                book: book,
                readingSession: readingSession,
                isShowingQuiz: $isShowingQuiz,
                makeQuizEngine: makeQuizEngineForReading,
                isRecordingFeedbackVideo: feedbackVideoRecorder != nil,
                endReading: {
                    Task {
                        await finishReading()
                    }
                },
                endQuiz: {
                    self.readingSession = nil
                }
            )
        }
    }

    /// 読書を終えた後のクイズと、履歴の答え直しで使う `QuizEngine` を作る。開発者メニューで偽のクイズに切り替えている時は、選んだ動きをする偽のクイズを返す。
    private func makeQuizEngineForReading() -> any QuizEngine {
        #if DEBUG
            if let fakeQuizBehavior {
                return DeveloperMenuFakeQuizEngine(behavior: fakeQuizBehavior)
            }
        #endif
        #if DEBUG
            return FoundationModelsQuizEngine(
                quizGenerationInput: quizGenerationSelectionForReading.input,
                quizGenerationModel: quizGenerationSelectionForReading.model,
                currentReadingPageImages: currentReadingPageImages,
                apiKey: quizModelAPIKeyStore.loadedAPIKey(quizGenerationModel: quizGenerationSelectionForReading.model),
                questionPromptCandidate: promptCandidateSelectionForReading.question,
                judgementPromptCandidate: promptCandidateSelectionForReading.judgement
            )
        #else
            return FoundationModelsQuizEngine()
        #endif
    }

    #if DEBUG
        /// 問いを作る時と答えを判定する時に使う指示の文の候補。開発者メニューのあるビルドでは開発者メニューで選んだ値。
        private var promptCandidateSelectionForReading: (question: QuestionPromptCandidate, judgement: JudgementPromptCandidate) {
            promptCandidateSelection(
                storedQuestionPromptCandidate: storedQuestionPromptCandidate,
                storedJudgementPromptCandidate: storedJudgementPromptCandidate,
                hasDeveloperMenu: hasDeveloperMenu
            )
        }
    #endif

    /// 問いを作る時に使う入力とモデル。開発者メニューのあるビルドでは開発者メニューで選んだ値、配るビルドでは本文の文字列と端末内のモデル。
    private var quizGenerationSelectionForReading: (input: QuizGenerationInput, model: QuizGenerationModel) {
        #if DEBUG
            quizGenerationSelection(
                storedInput: storedQuizGenerationInput,
                storedModel: storedQuizGenerationModel,
                hasDeveloperMenu: hasDeveloperMenu
            )
        #else
            quizGenerationSelection(storedInput: nil, storedModel: nil, hasDeveloperMenu: hasDeveloperMenu)
        #endif
    }

    /// 読書で使う画面の取り込みを作る。開発者メニューで偽の取り込みに切り替えている時は、偽の取り込みを返す。
    private func makeScreenCaptureForReading() -> any ScreenCapture {
        #if DEBUG
            if usesFakeReading {
                return makeDeveloperMenuFakeScreenCapture(interrupts: interruptsFakeReading)
            }
        #endif
        return makeScreenCapture()
    }

    /// 読書中に取り込んだ画像の流れ `capturedImages` から、doquiz が出ている間に届いた画像を除いた流れを返す (`imagesShownOutsideDoquiz`)。
    /// 開発者メニューで偽の取り込みに切り替えている時は、そのまま返す (偽の取り込みは doquiz の画面を映さず、中継を通すと画像を待たずに引き出して、
    /// 途中で止まるまでの時間が変わるため)。
    private func capturedImagesShownOutsideDoquiz(capturedImages: AsyncThrowingStream<CGImage, any Error>) -> AsyncThrowingStream<CGImage, any Error> {
        #if DEBUG
            if usesFakeReading {
                return capturedImages
            }
        #endif
        return imagesShownOutsideDoquiz(
            capturedImages: capturedImages,
            // doquiz が背面にない間 (前面と、iOS の表示が上に出ている inactive の間) は、doquiz かその上の iOS の表示が画面に出ているため。
            isShowingDoquiz: { !isDoquizInBackground },
            // doquiz の画面として除いた画像は、本文を抽出しておらず残すものが無いため捨てる (品質チェックの報告はこの中継を通らない)。
            recordExcludedScreen: { _ in }
        )
    }

    /// 読書で使う本文の抽出を作る。開発者メニューで偽の取り込みに切り替えている時は、決まった本文を返す偽の抽出を返す。
    private func makePageTextExtractorForReading() -> any PageTextExtractor {
        #if DEBUG
            if usesFakeReading {
                return FixedPageTextExtractor(pageText: developerMenuFakeReadingPageText)
            }
        #endif
        return VisionPageTextExtractor()
    }

    /// 無料の回数を使い切って出した購入の画面を閉じた時に、トライアル中か購入済みになっていれば、使い切ったことの案内を消す。
    ///
    /// 読書は自動では始めず、利用者がもう一度「読書を始める」を押して始める (owner の決定「もう一度押させても良さそう。違う操作だし」
    /// https://github.com/bannzai/doquiz/pull/84#issuecomment-7071830203 )。
    /// 購入していないまま閉じた時と、購入の状態を取得し直しても取得できなかった時は、案内をそのまま残す。
    /// 購入の画面を閉じた後に 1 回だけ呼ぶ前提。購入の画面の境界は、次の「読書を始める」で使うため持ったままにする。
    ///
    /// 購入の状態を取り直している間 (やり直しを含めて最長およそ 30 秒) に、利用者が次の「読書を始める」を押せる。
    /// 取り直し終えた時は、案内がまだ使い切ったことの案内で、次の読書を始めている途中でない時だけ消す
    /// (待っている間に押した次の回が別の案内を出していたら、その案内を消さないため)。
    private func clearFreeReadingsUsedUpGuideAfterPurchase() {
        guard isCheckingPurchaseAfterPurchaseSheet, let purchaseService = purchaseSheetPurchaseService?.purchaseService else {
            return
        }
        isCheckingPurchaseAfterPurchaseSheet = false
        Task {
            guard let purchaseState = try? await fetchPurchaseStateRetrying(purchaseService: purchaseService) else {
                return
            }
            if clearsFreeReadingsUsedUpGuide(purchaseState: purchaseState, readingGuide: readingGuide, isStartingReading: isStartingReading) {
                readingGuide = nil
            }
        }
    }

    /// 読書を始めるかを決める購入の境界を返す。無料の回数を使い切って出した購入の画面の境界があり、作り方が変わっていなければそれを返し、
    /// それ以外は新しく作る。
    private func purchaseServiceForReading() -> any PurchaseService {
        guard
            let purchaseSheetPurchaseService,
            reusesPurchaseSheetPurchaseService(purchaseSheetKindID: purchaseSheetPurchaseService.kindID, currentKindID: purchaseServiceSource.kindID)
        else {
            return purchaseServiceSource.makePurchaseService()
        }
        return purchaseSheetPurchaseService.purchaseService
    }

    /// 読書を始める。取り込みが始まったら読書中の画面を出し、ページを足す処理を動かす。
    ///
    /// 始められなかった時は、読書の記録を残さず、この画面に案内を出す。取り込みが途中で止まった時は、読書を終えて案内を出す。
    /// 無料の回数を使い切っていてトライアル中でも購入済みでもない時は、取り込みを始めずに購入の画面を出す。
    /// 始めている途中にもう一度呼ばれた時は何もしない。
    private func beginReading() {
        guard !isStartingReading else {
            return
        }
        isStartingReading = true
        readingGuide = nil
        currentReadingPageImages = []
        // 読書を始めた時の入力で決め、読書の途中で開発者メニューの選択を変えても、画像の数と保存したページの数をずらさないようにする。
        let quizGenerationInputAtReadingStart = quizGenerationSelectionForReading.input
        let screenCapture = makeScreenCaptureForReading()
        let purchaseService = purchaseServiceForReading()
        Task {
            do {
                let startedReading = try await startReading(
                    book: book,
                    purchaseService: purchaseService,
                    loadFreeReadingStartCount: freeReadingStartCount.loadedCount,
                    countFreeReadingStart: freeReadingStartCount.increment,
                    screenCapture: screenCapture,
                    modelContext: modelContext,
                    currentDateTime: { Date() },
                    save: modelContext.save
                )
                let feedbackVideoRecorder =
                    recordsFeedbackVideo(isFeedbackEnabled: isFeedbackEnabled, appDistribution: appDistribution)
                    ? startFeedbackVideoRecording(
                        readingSession: startedReading.readingSession,
                        readingSessions: (try? modelContext.fetch(FetchDescriptor<ReadingSession>())) ?? [startedReading.readingSession],
                        directoryURL: feedbackRecordingsDirectoryURL
                    )
                    : nil
                let pageSaving = Task {
                    try await saveCapturedPages(
                        capturedImages: capturedImagesShownOutsideDoquiz(capturedImages: startedReading.capturedImages),
                        readingSession: startedReading.readingSession,
                        pageTextExtractor: makePageTextExtractorForReading(),
                        modelContext: modelContext,
                        currentDateTime: { Date() },
                        // 除いた画面は品質チェックの報告にだけ出し、アプリでは残さない (本文でない画面の文を保存しないため)。
                        recordExcludedScreen: { _ in },
                        pauseAfterEachImage: readingPauseAfterEachImage,
                        recordCapturedImage: { capturedImage in
                            feedbackVideoRecorder?.append(image: capturedImage, capturedDateTime: Date())
                        },
                        keepPageImage: { capturedImage in
                            currentReadingPageImages = keptPageImages(
                                currentReadingPageImages: currentReadingPageImages,
                                capturedImage: capturedImage,
                                quizGenerationInputAtReadingStart: quizGenerationInputAtReadingStart
                            )
                        },
                        save: modelContext.save
                    )
                }
                self.screenCapture = screenCapture
                self.pageSaving = pageSaving
                self.feedbackVideoRecorder = feedbackVideoRecorder
                isShowingQuiz = false
                readingSession = startedReading.readingSession
                isStartingReading = false
                do {
                    try await pageSaving.value
                } catch {
                    await finishReading()
                }
            } catch {
                readingGuide = readingStartFailureGuide(error: error)
                isStartingReading = false
                if error is FreeReadingsUsedUpError {
                    purchaseSheetPurchaseService = (kindID: purchaseServiceSource.kindID, purchaseService: purchaseService)
                    isCheckingPurchaseAfterPurchaseSheet = true
                    presentedPurchase = PresentedPurchase(id: UUID(), purchaseService: purchaseService)
                }
            }
        }
    }

    /// 続いている読書を終えて、読書中の画面をクイズの画面に切り替える。読書中でなければ何もしない。
    ///
    /// 取り込みが途中で止まっていた時は、クイズを出さずに読書中の画面を閉じて、この画面にその案内を出す。
    /// 読書の記録を保存できなかった時も、クイズを出さずに読書中の画面を閉じて、この画面にエラーの内容を出す
    /// (取り込みは既に止まっていて、読書中の画面の「取り込み中」が事実と違う表示になるため)。
    /// 終えている途中にもう一度呼ばれた時は何もしない (後から終わった方が、先の保存の失敗の案内を消さないようにするため)。
    private func finishReading() async {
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
                    save: modelContext.save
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

/// 本の画面の上に、画面全体を覆って出す画面。読書中は読書中の画面を出し、読書を終えた後はクイズの画面に切り替える。
///
/// 切り替えを本の画面の覆いの中に直接書かず、この型で受けるのは、覆いが出ている間に変わった `isShowingQuiz` を読み直して中身を切り替えるため。
private struct ReadingAndQuizView: View {
    /// 読んでいる本。
    let book: Book
    /// 続いている読書の記録か、クイズを出している読書の記録。
    let readingSession: ReadingSession
    /// クイズの画面に切り替えたか。本の画面が、読書を終えられた時に true にする。
    @Binding var isShowingQuiz: Bool
    /// クイズで使う `QuizEngine` を作る操作。クイズの画面に切り替えた時に呼ぶ。
    let makeQuizEngine: () -> any QuizEngine
    /// 読書の画面を、フィードバックのために動画に残しているか。
    let isRecordingFeedbackVideo: Bool
    /// 「読書を終える」を押した時に呼ぶ操作。
    let endReading: () -> Void
    /// クイズを終えて本の画面に戻る時に呼ぶ操作。
    let endQuiz: () -> Void

    var body: some View {
        if isShowingQuiz {
            QuizView(book: book, readingSession: readingSession, quizEngine: makeQuizEngine(), endQuiz: endQuiz)
        } else {
            ReadingView(book: book, readingSession: readingSession, isRecordingFeedbackVideo: isRecordingFeedbackVideo, endReading: endReading)
        }
    }
}
