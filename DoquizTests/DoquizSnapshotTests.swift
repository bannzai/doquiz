import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest

@testable import Doquiz

// nonisolated にするのは、ターゲットの既定の隔離 (SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor) のままだと、
// XCTestCase の nonisolated な init を main actor の init で上書きする扱いになりコンパイルできないため。
// 画面を描く各メソッドは @MainActor にしている
/// 主要な画面を描いて基準画像 (`__Snapshots__/DoquizSnapshotTests/`) と比べ、見た目 (文言・色・余白・アイコン) の変化を検出する。
///
/// 画面の文言は日本語だけのため (`documents/DIRECTION.md`「決めたこと」の 2026-11-28 の行)、日本語の 1 枚だけを撮る。
/// 基準画像は CI (`.github/workflows/snapshot-testing.yml`) の simulator で撮ったものだけを使う (機種・OS で描画が変わるため)。
/// 撮り直しは同じ workflow の手動起動で行う。
/// テストの名前は基準画像のファイル名になるため、ASCII にしている (仮名のファイル名は、artifact の zip と git を通る間に
/// Unicode の正規化の違いで別の名前になり、基準画像が見つからなくなるおそれがあるため)。
nonisolated final class DoquizSnapshotTests: XCTestCase {
    /// 本が 1 冊も無いホーム (本を選ぶ画面)。
    @MainActor func testHomeWithoutBooks() throws {
        assertScreenSnapshot(of: try withAppEnvironment(NavigationStack { BookListView() }, bookTitles: []))
    }

    /// 読んでいない本が 2 冊あるホーム。読書の記録がある本は最後に読んだ時期を今の日時から求めて出すため、読書の記録の無い本だけにして描画を固定する。
    @MainActor func testHomeWithBooks() throws {
        assertScreenSnapshot(of: try withAppEnvironment(NavigationStack { BookListView() }, bookTitles: ["学問のすすめ", "蜘蛛の糸"]))
    }

    /// 端末内のモデルが使えない時の案内を出したホーム。
    @MainActor func testHomeWithQuizUnavailableGuide() throws {
        assertScreenSnapshot(
            of: try withAppEnvironment(
                NavigationStack { BookListView() }
                    .environment(\.quizUnavailableGuide, quizUnavailableGuide(availability: .unavailable(.deviceNotEligible))),
                bookTitles: []
            )
        )
    }

    /// 読んでいない本の画面 (読書を始める前)。
    @MainActor func testBook() throws {
        let book = Book(id: UUID(), createdDateTime: Date(timeIntervalSince1970: 0), title: "学問のすすめ", questionKinds: [.comprehension], questionGuidance: nil)
        assertScreenSnapshot(of: try withAppEnvironment(NavigationStack { BookView(book: book) }, bookTitles: [], insertedBook: book))
    }

    /// 四択の問いに答える前のクイズの画面 (4 問中の 1 問目)。
    @MainActor func testQuizQuestion() throws {
        assertScreenSnapshot(
            of: try withAppEnvironment(
                NavigationStack {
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
    @MainActor func testPurchase() {
        assertScreenSnapshot(of: PurchaseView(purchaseService: makeDeveloperMenuFakePurchaseService(behavior: .returnsPackages)))
    }

    /// 設定の画面。
    @MainActor func testSettings() {
        assertScreenSnapshot(of: NavigationStack { SettingsView() })
    }

    /// 見本の読書の画面を横書きで開いた直後 (1 ページ目)。
    @MainActor func testSampleReadingHorizontal() {
        assertScreenSnapshot(
            of: SampleReadingView(book: sampleReadingMisakiBook, writingDirection: .horizontal, showsRuby: true, showsPageNumber: true)
        )
    }

    /// 見本の読書の画面を縦書きで開いた直後 (1 ページ目)。
    @MainActor func testSampleReadingVertical() {
        assertScreenSnapshot(
            of: SampleReadingView(book: sampleReadingMisakiBook, writingDirection: .vertical, showsRuby: true, showsPageNumber: true)
        )
    }

    /// 読書アプリの操作中の画面に似た表示 (見本の読書の画面と、読書アプリを模倣した見た目の画面のメニュー)。
    @MainActor func testSampleReadingAppControlsOverlay() {
        assertScreenSnapshot(
            of: SampleReadingAppControlsOverlay(
                lines: sampleReadingReadingAppControlsLines(book: sampleReadingMisakiBook, pageNumber: 3, pageCount: 10),
                progress: 0.3,
                close: {}
            )
            .background(Color(red: 0.98, green: 0.97, blue: 0.94))
        )
    }

    /// iOS の通知に似た表示 (見本の読書の画面と、読書アプリを模倣した見た目の画面の台本)。
    @MainActor func testSampleReadingNotificationOverlay() {
        assertScreenSnapshot(
            of: SampleReadingNotificationOverlay(systemImageName: "calendar", lines: sampleReadingSystemNotificationLines)
                .background(Color(red: 0.98, green: 0.97, blue: 0.94))
        )
    }

    /// `view` を iPhone の画面の大きさで描き、テストの名前の基準画像と比べる。基準画像が無い時は撮って失敗する。
    @MainActor private func assertScreenSnapshot(
        of view: some View,
        file: StaticString = #filePath,
        testName: String = #function,
        line: UInt = #line
    ) {
        assertSnapshot(
            of: UIHostingController(
                rootView: view.environment(\.locale, Locale(identifier: "ja_JP"))
                    // 動きを止めるのは、画面を key window に置いた直後に撮るため。動きのままだと、画面が出た時に始まる動き
                    // (クイズの進み具合の線が伸びる) の始まりの状態が写る (CI の run 50475238792)。止めると動いた後の状態がすぐに描かれる
                    .transaction { $0.disablesAnimations = true }
            ),
            // 1 秒待つのは、偽の購入から商品を取得し終えた後の購入の画面を撮るため (待たない撮り方と比べておらず、待ちが要るかは確かめていない)
            as: Snapshotting<UIViewController, UIImage>.wait(
                for: 1,
                // iPhone 13 (6.1 インチ) は利用者の多い画面の大きさ。変えたら基準画像を撮り直す。
                // perceptualPrecision 0.98 は、人の目で見分けられない程度の色の差 (material の半透明の描画の揺れ) を一致とみなすため。
                // 文言・余白・アイコンの変化はこれより大きな差になる
                // drawHierarchyInKeyWindow はアプリの key window に置いて描くため。layer をそのまま描く既定の撮り方では、
                // ナビゲーションバーのボタン (ホームの設定の入口) が写らなかった (CI の run 50473294290)
                on: .image(on: .iPhone13, drawHierarchyInKeyWindow: true, perceptualPrecision: 0.98)
            ),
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
    @MainActor private func withAppEnvironment(_ view: some View, bookTitles: [String], insertedBook: Book? = nil) throws -> some View {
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
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: "DoquizSnapshotTests"))
        userDefaults.removePersistentDomain(forName: "DoquizSnapshotTests")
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
