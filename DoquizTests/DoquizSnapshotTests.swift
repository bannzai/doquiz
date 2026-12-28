import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest

@testable import Doquiz

// nonisolated にするのは、ターゲットの既定の隔離 (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor) のままだと、
// XCTestCase の nonisolated な init を main actor の init で上書きする扱いになりコンパイルできないため。
// 画面を描く各メソッドは @MainActor にしている
/// 主要な画面を描いて基準画像 (`__Snapshots__/DoquizSnapshotTests/`) と比べ、見た目 (文言・色・余白・アイコン) の変化を検出する。
/// 色の変化は、画素ごとの差が `assertScreenSnapshot` の perceptualPrecision の許容を超えた時だけ検出する。
///
/// 画面の文言は日本語だけのため (`documents/DIRECTION.md`「決めたこと」の 2026-11-28 の行)、日本語の 1 枚だけを撮る。
/// 基準画像は CI (`.github/workflows/snapshot-testing.yml`) の simulator で撮ったものだけを使う (機種・OS で描画が変わるため)。
/// 撮り直しは同じ workflow の手動起動で行う。
/// テストの名前は基準画像のファイル名になるため、ASCII にしている (仮名のファイル名は、artifact の zip と git を通る間に
/// Unicode の正規化の違いで別の名前になり、基準画像が見つからなくなるおそれがあるため)。
nonisolated final class DoquizSnapshotTests: XCTestCase {
    /// 本が 1 冊も無いホーム (本を選ぶ画面)。
    @MainActor func testHomeWithoutBooks() throws {
        try assertScreenSnapshot(view: try withAppEnvironment(view: NavigationStack { BookListView() }, bookTitles: []))
    }

    /// 読んでいない本が 2 冊あるホーム。読書の記録がある本は最後に読んだ時期を今の日時から求めて出すため、読書の記録の無い本だけにして描画を固定する。
    @MainActor func testHomeWithBooks() throws {
        try assertScreenSnapshot(view: try withAppEnvironment(view: NavigationStack { BookListView() }, bookTitles: ["学問のすすめ", "蜘蛛の糸"]))
    }

    /// 端末内のモデルが使えない時の案内を出したホーム。
    @MainActor func testHomeWithQuizUnavailableGuide() throws {
        try assertScreenSnapshot(
            view: try withAppEnvironment(
                view: NavigationStack { BookListView() }
                    .environment(\.quizUnavailableGuide, quizUnavailableGuide(availability: .unavailable(.deviceNotEligible))),
                bookTitles: []
            )
        )
    }

    /// 読んでいない本の画面 (読書を始める前)。
    @MainActor func testBook() throws {
        let book = Book(id: UUID(), createdDateTime: Date(timeIntervalSince1970: 0), title: "学問のすすめ", questionKinds: [.comprehension], questionGuidance: nil)
        try assertScreenSnapshot(view: try withAppEnvironment(view: NavigationStack { BookView(book: book) }, bookTitles: [], insertedBook: book))
    }

    /// 四択の問いに答える前のクイズの画面 (4 問中の 1 問目)。
    @MainActor func testQuizQuestion() throws {
        try assertScreenSnapshot(
            view: try withAppEnvironment(
                view: NavigationStack {
                    QuizQuestionView(
                        question: Question(
                            id: UUID(),
                            createdDateTime: Date(timeIntervalSince1970: 0),
                            kind: .comprehension,
                            text: "筆者が学問をすすめる理由として本文に合うものはどれですか",
                            choices: ["身分は生まれで決まるから", "学ぶかどうかで人の違いが生まれるから", "学問は楽しいから", "国が学問を命じたから"],
                            modelAnswer: "学ぶかどうかで人の違いが生まれるから",
                            evidenceQuote: "されば賢人と愚人との別は、学ぶと学ばざるとによりてできるものなり。",
                            readingSession: nil
                        ),
                        position: (index: 0, count: 4),
                        // 答える前の画面を描くだけで判定を呼ばないため、問いは空、判定は false にしている
                        quizEngine: FixedQuizEngine(availability: .available, questions: [], modelJudgement: false),
                        nextButtonTitle: "次の問いへ",
                        goNext: {},
                        leaveButtonTitle: "クイズを終える",
                        leave: {},
                        canLeaveBeforeAnswering: true
                    )
                },
                bookTitles: []
            )
        )
    }

    /// 商品を取得できた購入の画面 (購入もトライアルもしていない利用者)。
    @MainActor func testPurchase() throws {
        try assertScreenSnapshot(view: PurchaseView(purchaseService: makeDeveloperMenuFakePurchaseService(behavior: .returnsPackages)))
    }

    /// 設定の画面。
    @MainActor func testSettings() throws {
        try assertScreenSnapshot(view: NavigationStack { SettingsView() })
    }

    /// 見本の読書の画面を横書きで開いた直後 (1 ページ目)。
    @MainActor func testSampleReadingHorizontal() throws {
        try assertScreenSnapshot(
            view: SampleReadingView(book: sampleReadingMisakiBook, writingDirection: .horizontal, showsRuby: true, showsPageNumber: true)
        )
    }

    /// 見本の読書の画面を縦書きで開いた直後 (1 ページ目)。
    @MainActor func testSampleReadingVertical() throws {
        try assertScreenSnapshot(
            view: SampleReadingView(book: sampleReadingMisakiBook, writingDirection: .vertical, showsRuby: true, showsPageNumber: true)
        )
    }

    /// 読書アプリの操作中の画面に似た表示 (見本の読書の画面と、読書アプリを模倣した見た目の画面のメニュー)。
    @MainActor func testSampleReadingAppControlsOverlay() throws {
        try assertScreenSnapshot(
            view: SampleReadingAppControlsOverlay(
                lines: sampleReadingReadingAppControlsLines(book: sampleReadingMisakiBook, pageNumber: 3, pageCount: 10),
                progress: 0.3,
                close: {}
            )
            .background(sampleReadingPaperColor)
        )
    }

    /// iOS の通知に似た表示 (見本の読書の画面と、読書アプリを模倣した見た目の画面の台本)。
    @MainActor func testSampleReadingNotificationOverlay() throws {
        try assertScreenSnapshot(
            view: SampleReadingNotificationOverlay(systemImageName: "calendar", lines: sampleReadingSystemNotificationLines)
                .background(sampleReadingPaperColor)
        )
    }

    /// `view` を iPhone の画面の大きさで描き、テストの名前の基準画像と比べる。合わない時は、画面が変わり終えるのを待って比べ直してから失敗する。基準画像が無い時は撮って失敗する。
    @MainActor private func assertScreenSnapshot(
        view: some View,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) throws {
        let hostingController = UIHostingController(rootView: view.environment(\.locale, Locale(identifier: "ja_JP")))
        // window scene に繋いだ window でないと画面が出た扱いにならず、onAppear と task が始まらないため、アプリの scene を使う
        let window = UIWindow(windowScene: try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene))
        window.frame = CGRect(origin: .zero, size: try XCTUnwrap(ViewImageConfig.iPhone13.size))
        window.rootViewController = hostingController
        window.isHidden = false
        // iPhone 13 (6.1 インチ) は利用者の多い画面の大きさ。
        // perceptualPrecision 0.9 (画素ごとの色の差 ΔE 10 まで) は、ナビゲーションバーの半透明のボタンの縁の描画の揺れを一致とみなすため。
        // 揺れは同じ head の run で ΔE 約 7.06 (precision 0.929) まで出て、0.98 では落ちた (CI の run 50479876494・50481579856 の 2 回目)。
        // 文言・余白・アイコンの変化は文字と背景の差 (ΔE 数十以上) になり、これでも落ちる (見出しを 1 文字変えた run 50483655689)。
        // ΔE 10 未満の色だけの変化は検出しない。紙の色を白に変える程度の淡い背景色の変化はこれに当たると見積もっている
        // (色の値からの計算で ΔE76 約 4.4。画面に描いた画像での実測はしていない)
        // drawHierarchyInKeyWindow はアプリの key window に置いて描くため。layer をそのまま描く既定の撮り方では、
        // ナビゲーションバーのボタン (ホームの設定の入口) が写らなかった (CI の run 50473294290)
        let snapshotting = Snapshotting<UIViewController, UIImage>.image(on: .iPhone13, drawHierarchyInKeyWindow: true, perceptualPrecision: 0.9)
        // 先に自分の window に置いて main の run loop を回すのは、画面が出た時に変わる状態 (クイズの進み具合の線が伸びる・
        // 偽の購入から商品を取得する) を描き終えてから撮るため。assertSnapshot は画面を window に置いた直後に同期で撮り、
        // その時点ではまだ変わる前の状態が写った (CI の run 50475238792・50476803576)。1 秒は進み具合の線の動き (0.5 秒) より長い時間。
        // 1 秒待っても線が伸びる前の画像が撮られたことがあるため (CI の run 52243963819)、基準画像と合うまで待ち直す。
        // 上限を秒数でなく回数にするのは、遅いマシンでは 1 回撮るだけで秒数を使い切り、待ち直せないため。5 回は、合わない画面 1 つに
        // かける待ちを 5 秒に抑えつつ、1 秒では足りなかった描画に 5 倍の時間を渡す回数
        for _ in 0..<5 {
            window.rootViewController = hostingController
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
            // 撮る処理が key window に置き直せるよう、自分の window から外す
            window.rootViewController = nil
            // named の "1" は、下の assertSnapshot が名前を渡されない時に付ける番号で、同じ基準画像を読むため。
            // record の .never は、待っている途中の画像を基準画像として書かないため
            if verifySnapshot(of: hostingController, as: snapshotting, named: "1", record: .never, file: file, testName: testName, line: line) == nil {
                break
            }
        }
        assertSnapshot(
            of: hostingController,
            as: snapshotting,
            file: file,
            testName: testName,
            line: line
        )
    }

    /// `view` に、アプリの入口 (`DoquizApp`) が渡すのと同じ environment をテスト用の値で渡して返す。
    ///
    /// 保存先はメモリ内で、本の名前 `bookTitles` の本 (読書の記録は無し) と `insertedBook` を入れる。
    /// 購入の状態は開発者メニューの偽の購入 (商品を返す = 購入していない) で確かめさせ、RevenueCat に触れない。
    /// アプリの設定はテストのための UserDefaults に置き、端末の設定と前のテストの値を読まない。
    @MainActor private func withAppEnvironment(view: some View, bookTitles: [String], insertedBook: Book? = nil) throws -> some View {
        let modelContainer = try makeModelContainer(isStoredInMemoryOnly: true)
        for (index, title) in bookTitles.enumerated() {
            // 登録の日時を本ごとにずらすのは、一覧が登録の新しい順に並ぶため。並びを bookTitles の順にする
            modelContainer.mainContext.insert(
                Book(
                    id: UUID(),
                    createdDateTime: Date(timeIntervalSince1970: TimeInterval(bookTitles.count - index)),
                    title: title,
                    questionKinds: [.comprehension],
                    questionGuidance: nil
                )
            )
        }
        if let insertedBook {
            modelContainer.mainContext.insert(insertedBook)
        }
        try modelContainer.mainContext.save()
        let userDefaultsSuiteName = "DoquizSnapshotTests"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: userDefaultsSuiteName))
        userDefaults.removePersistentDomain(forName: userDefaultsSuiteName)
        userDefaults.set(DeveloperMenuFakePurchaseBehavior.returnsPackages.rawValue, forKey: developerMenuFakePurchaseBehaviorKey)
        return
            view
            .defaultAppStorage(userDefaults)
            .modelContainer(modelContainer)
            .environment(FreeReadingStartCount(store: makeInMemoryFreeReadingStartCountStore()))
            .environment(makeInMemoryQuizModelAPIKeyStore())
            .environment(\.feedbackRecordingsDirectoryURL, makeTestLaunchFeedbackRecordingsDirectoryURL())
    }
}
