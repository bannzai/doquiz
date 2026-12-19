#if DEBUG
    import Foundation
    import Observation
    import RevenueCat

    /// 開発者メニューの「偽の購入」の切り替えを保存する、UserDefaults のキー。値が無い時は、実物 (RevenueCat の SDK) で購入する。
    let developerMenuFakePurchaseBehaviorKey = "developerMenuFakePurchaseBehavior"

    /// 開発者メニューで選ぶ、偽の購入の動き。定義の順を、開発者メニューで切り替える順に使う。
    ///
    /// `@AppStorage` が main actor の外からも値を読み書きできるよう、main actor に属さない型にしている。
    nonisolated enum DeveloperMenuFakePurchaseBehavior: String, CaseIterable {
        /// 月額・年額・買い切りの 3 つの商品を返す。利用者は購入しておらず、トライアルを使える。
        case returnsPackages
        /// 商品の取得に失敗する。
        case failsToGetPackages
        /// 利用者がトライアル中である。
        case inTrial
        /// 利用者が購入済みである。
        case purchased
        /// 3 つの商品を返すが、利用者が購入を取り消す (購入しても購入していないままになる)。
        case cancelsPurchase
        /// 3 つの商品を返すが、購入と復元に失敗する。
        case failsToPurchaseAndRestore
        /// 3 つの商品を返すが、購入が保留になる (保護者の承認を待っている場面)。
        case purchaseBecomesPending
        /// 購入していない利用者として 3 つの商品を返した直後に、購入済みに変わる (端末に持っていた古い状態の後に、新しい状態が届く場面)。
        case becomesPurchasedAfterGettingPackages
        /// 初めの 1 回だけ商品の取得に失敗し、取得し直すと、3 つの商品を返した直後に購入済みに変わる。
        case failsToGetPackagesOnceThenBecomesPurchased
    }

    /// 偽の購入で、商品を購入した時に起きること。
    enum DeveloperMenuFakePurchaseResult {
        /// 購入できる。
        case succeeds
        /// 利用者が購入を取り消す。取り消すのは、偽の購入の確認 (`DeveloperMenuFakePurchaseConfirmation`) で取り消した時。
        case isCancelled
        /// 購入に失敗する。
        case fails
        /// 購入が保留になる (`PurchasePendingError` を投げる)。
        case isPending
    }

    /// 開発者メニューに出す、今の購入の動きの名前を返す。偽の購入に切り替えていない時 (nil) は実物の名前を返す。
    func developerMenuFakePurchaseBehaviorLabel(behavior: DeveloperMenuFakePurchaseBehavior?) -> String {
        switch behavior {
        case nil:
            "実物"
        case .returnsPackages:
            "商品を返す"
        case .failsToGetPackages:
            "商品を取得できない"
        case .inTrial:
            "トライアル中"
        case .purchased:
            "購入済み"
        case .cancelsPurchase:
            "購入を取り消す"
        case .failsToPurchaseAndRestore:
            "購入と復元に失敗する"
        case .purchaseBecomesPending:
            "購入が保留になる"
        case .becomesPurchasedAfterGettingPackages:
            "開いた後に購入済みに変わる"
        case .failsToGetPackagesOnceThenBecomesPurchased:
            "取得し直すと購入済みに変わる"
        }
    }

    /// 開発者メニューの切り替えを 1 回押した後の購入の動きを返す。実物 → `DeveloperMenuFakePurchaseBehavior` の定義の順 → 実物、と一巡する。
    func nextDeveloperMenuFakePurchaseBehavior(behavior: DeveloperMenuFakePurchaseBehavior?) -> DeveloperMenuFakePurchaseBehavior? {
        guard let behavior else {
            return DeveloperMenuFakePurchaseBehavior.allCases.first
        }
        return DeveloperMenuFakePurchaseBehavior.allCases.drop { $0 != behavior }.dropFirst().first
    }

    /// 開発者メニューで選んだ動き `behavior` をする、偽の購入を作る。
    func makeDeveloperMenuFakePurchaseService(behavior: DeveloperMenuFakePurchaseBehavior) -> DeveloperMenuFakePurchaseService {
        switch behavior {
        case .returnsPackages:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .purchased
            )
        case .failsToGetPackages:
            DeveloperMenuFakePurchaseService(
                packages: nil,
                packagesFailureCount: 0,
                introEligibilityStatus: .unknown,
                purchaseState: .notPurchased,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .notPurchased
            )
        case .inTrial:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .ineligible,
                purchaseState: .inTrial,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .inTrial
            )
        case .purchased:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .ineligible,
                purchaseState: .purchased,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .purchased
            )
        case .cancelsPurchase:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .isCancelled,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .notPurchased
            )
        case .failsToPurchaseAndRestore:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .fails,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: nil
            )
        case .purchaseBecomesPending:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .isPending,
                purchaseStateAfterGettingPackages: nil,
                restoredPurchaseState: .notPurchased
            )
        case .becomesPurchasedAfterGettingPackages:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 0,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: .purchased,
                restoredPurchaseState: .purchased
            )
        case .failsToGetPackagesOnceThenBecomesPurchased:
            DeveloperMenuFakePurchaseService(
                packages: makeDeveloperMenuFakePurchasePackages(),
                packagesFailureCount: 1,
                introEligibilityStatus: .eligible,
                purchaseState: .notPurchased,
                purchaseResult: .succeeds,
                purchaseStateAfterGettingPackages: .purchased,
                restoredPurchaseState: .purchased
            )
        }
    }

    /// アプリの画面が今使っている偽の購入と、それを作った時の動き。まだ作っていない時と、開発者メニューで動きを切り替えた後は nil。
    ///
    /// 画面ごとに作らず 1 つを使い回すのは、偽の購入が購入の状態を自分の中に覚えているため。ある画面 (ホーム・本の画面・設定の画面) で購入した結果を、
    /// ほかの画面からも読めるようにする (実物の購入の境界 `RevenueCatPurchaseService` も、画面ごとに作っても購入の状態が 1 つになる。根拠は `RevenueCatPurchaseService` の説明)。
    private var developerMenuFakePurchaseInUse: (behavior: DeveloperMenuFakePurchaseBehavior, purchaseService: DeveloperMenuFakePurchaseService)?

    /// アプリの画面が使う、動き `behavior` をする偽の購入を返す。前に返した偽の購入が同じ動きで作ったものならそれを返し、
    /// まだ作っていない時と、違う動きで作ったものの時は、新しく作って次から返す。
    func developerMenuFakePurchaseServiceInUse(behavior: DeveloperMenuFakePurchaseBehavior) -> DeveloperMenuFakePurchaseService {
        if let developerMenuFakePurchaseInUse, developerMenuFakePurchaseInUse.behavior == behavior {
            return developerMenuFakePurchaseInUse.purchaseService
        }
        let purchaseService = makeDeveloperMenuFakePurchaseService(behavior: behavior)
        developerMenuFakePurchaseInUse = (behavior: behavior, purchaseService: purchaseService)
        return purchaseService
    }

    /// アプリの画面が今使っている偽の購入を捨て、次の `developerMenuFakePurchaseServiceInUse(behavior:)` で新しく作らせる。
    /// 開発者メニューで動きを切り替えた時に呼ぶ (切り替えを一巡させて同じ動きに戻した時も、購入していない初めの状態から確かめ直せるようにするため)。
    func discardDeveloperMenuFakePurchaseServiceInUse() {
        developerMenuFakePurchaseInUse = nil
    }

    /// 偽の購入で利用者が取り消す購入の、App Store の購入の確認の代わり。購入はこの確認で取り消されるまで終わらない。購入の画面は、待っている間だけ取り消すボタンを出す。
    ///
    /// 取り消しの購入はすぐ終わると画面が何も変わらず、UI テストが購入の処理が終わったことを画面から待てないため、
    /// 処理の途中 (購入のボタンを押せない) と、取り消した後 (押せるに戻る) を順に確かめられるように止めている。
    @Observable
    final class DeveloperMenuFakePurchaseConfirmation {
        /// 購入が、取り消されるのを待っているか。
        private(set) var isWaiting = false
        /// 待っている購入の回を見分ける値と、その回に取り消されたことを知らせる流れの終わらせ口。待っていなければ nil。
        @ObservationIgnored private var waitingPurchase: (id: UUID, cancellationContinuation: AsyncStream<Void>.Continuation)?

        /// `cancel` が呼ばれるか、呼んだタスクが取り消されるか、次の回の待ちが始まるまで待つ。
        ///
        /// 前の回の購入がまだ待っている時は (購入の画面を閉じて開き直した時)、前の回を取り消したことにしてから待つ。
        /// 終わる時は、自分の回がまだ待っている回である時だけ、待っていない状態に戻す (後から終わった前の回が、次の回の待ちを消さないため)。
        func waitForCancellation() async {
            let id = UUID()
            let (cancellation, cancellationContinuation) = AsyncStream<Void>.makeStream()
            waitingPurchase?.cancellationContinuation.finish()
            waitingPurchase = (id: id, cancellationContinuation: cancellationContinuation)
            isWaiting = true
            for await _ in cancellation {}
            guard waitingPurchase?.id == id else {
                return
            }
            waitingPurchase = nil
            isWaiting = false
        }

        /// 待っている購入を、利用者が取り消したことにする。待っていなければ何もしない。
        func cancel() {
            waitingPurchase?.cancellationContinuation.finish()
        }
    }

    /// 偽の購入が、商品の取得・購入・復元を失敗させる時に投げる error。
    struct DeveloperMenuFakePurchaseFailure: Error {}

    /// 決めた商品と状態を返す、偽の `PurchaseService`。RevenueCat の SDK も App Store も呼ばない。
    ///
    /// iOS Simulator と CI では App Store の商品を取得できないため、購入の画面を Simulator と UI テストと単体テストで確かめるのに使う
    /// (`documents/adr/0001-verify-on-external-machines.md`)。購入と復元で変わる状態を覚えるため class にしている。
    final class DeveloperMenuFakePurchaseService: PurchaseService {
        /// 返す商品。nil の時は、商品の取得に失敗する。
        private let fakePackages: [Package]?
        /// どの商品にも返す、利用者がトライアルを使えるか。
        private let introEligibilityStatus: IntroEligibilityStatus
        /// 利用者の今の購入の状態。購入と復元で変わる。
        private var purchaseState: PurchaseState
        /// 商品を購入した時に起きること。
        private let purchaseResult: DeveloperMenuFakePurchaseResult
        /// 商品を返した直後に変わる、購入の状態。nil の時は変わらない。
        /// 端末に持っていた古い状態で画面を出した後に、新しい状態が届く場面を作るためのもの。
        private let purchaseStateAfterGettingPackages: PurchaseState?
        /// 復元した後の購入の状態。nil の時は、復元に失敗する。
        private let restoredPurchaseState: PurchaseState?
        /// 利用者が取り消す購入 (`DeveloperMenuFakePurchaseResult.isCancelled`) が、取り消されるのを待つ確認。
        let purchaseConfirmation = DeveloperMenuFakePurchaseConfirmation()
        /// いちばん新しく返した `stateUpdates()` の stream の流し口。まだ 1 度も返していない時は nil。
        private var stateUpdatesContinuation: AsyncStream<PurchaseState>.Continuation?
        /// 商品の取得に、あと何回失敗するか。作る時に決めた回数から、失敗するたびに 1 ずつ減る。
        private var remainingPackagesFailureCount: Int

        /// 返す商品 `packages` (nil の時は取得に失敗する)、商品の取得に初めの何回失敗するか、利用者がトライアルを使えるか、初めの購入の状態、
        /// 商品を購入した時に起きること、商品を返した直後に変わる購入の状態 (nil の時は変わらない)、復元した後の購入の状態 (nil の時は復元に失敗する) を決めて作る。
        init(
            packages: [Package]?,
            packagesFailureCount: Int,
            introEligibilityStatus: IntroEligibilityStatus,
            purchaseState: PurchaseState,
            purchaseResult: DeveloperMenuFakePurchaseResult,
            purchaseStateAfterGettingPackages: PurchaseState?,
            restoredPurchaseState: PurchaseState?
        ) {
            fakePackages = packages
            remainingPackagesFailureCount = packagesFailureCount
            self.introEligibilityStatus = introEligibilityStatus
            self.purchaseState = purchaseState
            self.purchaseResult = purchaseResult
            self.purchaseStateAfterGettingPackages = purchaseStateAfterGettingPackages
            self.restoredPurchaseState = restoredPurchaseState
        }

        /// 購入の状態を `newPurchaseState` に変え、いちばん新しく返した `stateUpdates()` の stream に流す。
        private func changePurchaseState(newPurchaseState: PurchaseState) {
            purchaseState = newPurchaseState
            stateUpdatesContinuation?.yield(newPurchaseState)
        }

        /// 作る時に決めた商品を返す。商品が nil の時と、作る時に決めた「初めに失敗する回数」が残っている間は、`DeveloperMenuFakePurchaseFailure` を投げる。
        /// 「商品を返した直後に変わる購入の状態」を決めている時は、返す前に購入の状態をそれに変えて stream に流す。
        func packages() async throws -> [Package] {
            guard remainingPackagesFailureCount == 0 else {
                remainingPackagesFailureCount -= 1
                throw DeveloperMenuFakePurchaseFailure()
            }
            guard let fakePackages else {
                throw DeveloperMenuFakePurchaseFailure()
            }
            if let purchaseStateAfterGettingPackages {
                changePurchaseState(newPurchaseState: purchaseStateAfterGettingPackages)
            }
            return fakePackages
        }

        /// `packages` のどの商品にも、作る時に決めた「トライアルを使えるか」を返す。
        func introEligibilityStatuses(packages: [Package]) async -> [Package: IntroEligibilityStatus] {
            Dictionary(uniqueKeysWithValues: packages.map { ($0, introEligibilityStatus) })
        }

        /// 購入できる時は、購入の状態を、`package` のトライアルを使える時はトライアル中に、使えない時は購入済みに変えて返す。
        /// 利用者が取り消す時は、`purchaseConfirmation` で取り消されるまで待ってから、状態を変えずに今の状態を返す。購入に失敗する時は、状態を変えずに `DeveloperMenuFakePurchaseFailure` を投げる。保留になる時は、状態を変えずに `PurchasePendingError` を投げる。
        /// App Store の購入の確認は出さない。
        func purchase(package: Package) async throws -> PurchaseState {
            switch purchaseResult {
            case .succeeds:
                changePurchaseState(
                    newPurchaseState: purchaseTrialLengthText(package: package, introEligibilityStatus: introEligibilityStatus) == nil ? .purchased : .inTrial
                )
            case .isCancelled:
                await purchaseConfirmation.waitForCancellation()
            case .fails:
                throw DeveloperMenuFakePurchaseFailure()
            case .isPending:
                throw PurchasePendingError()
            }
            return purchaseState
        }

        /// 購入の状態を、作る時に決めた復元した後の状態に変えて返す。
        /// 復元した後の状態が nil の時は、状態を変えずに `DeveloperMenuFakePurchaseFailure` を投げる。
        func restore() async throws -> PurchaseState {
            guard let restoredPurchaseState else {
                throw DeveloperMenuFakePurchaseFailure()
            }
            changePurchaseState(newPurchaseState: restoredPurchaseState)
            return purchaseState
        }

        /// 今の購入の状態を返す。
        func state() async throws -> PurchaseState {
            purchaseState
        }

        /// 初めに今の購入の状態を流し、その後は購入・復元・「商品を返した直後に変わる購入の状態」で状態を変えるたびに、新しい状態を流す stream を返す
        /// (実物が、受け取り始めた時点で知っている状態を初めに流すのに合わせている)。
        /// 呼ぶたびに新しい stream を返し、前に返した stream は終える (状態の変化は、いちばん新しく返した stream にだけ流れる)。
        func stateUpdates() -> AsyncStream<PurchaseState> {
            stateUpdatesContinuation?.finish()
            let channel = AsyncStream.makeStream(of: PurchaseState.self)
            channel.continuation.yield(purchaseState)
            stateUpdatesContinuation = channel.continuation
            return channel.stream
        }
    }

    /// 偽の購入が返す、年額・月額・買い切りの 3 つの商品を作る。並びと値段とトライアルの長さは、購入の画面のモック
    /// (`documents/design/mock-2026-11-18/Purchase.dc.html`) に合わせた見本で、実物の値は App Store が返す。
    func makeDeveloperMenuFakePurchasePackages() -> [Package] {
        [
            makeDeveloperMenuFakePurchasePackage(
                packageType: .annual,
                localizedPriceString: "¥5,000",
                price: 5000,
                subscriptionPeriod: SubscriptionPeriod(value: 1, unit: .year),
                trialPeriod: SubscriptionPeriod(value: 1, unit: .week)
            ),
            makeDeveloperMenuFakePurchasePackage(
                packageType: .monthly,
                localizedPriceString: "¥500",
                price: 500,
                subscriptionPeriod: SubscriptionPeriod(value: 1, unit: .month),
                trialPeriod: SubscriptionPeriod(value: 1, unit: .week)
            ),
            makeDeveloperMenuFakePurchasePackage(
                packageType: .lifetime,
                localizedPriceString: "¥20,000",
                price: 20000,
                subscriptionPeriod: nil,
                trialPeriod: nil
            ),
        ]
    }

    /// 偽の商品を 1 つ作る。
    ///
    /// `subscriptionPeriod` が nil の時は更新の無い商品 (買い切り) に、`trialPeriod` が nil の時は無料のトライアルの無い商品にする。
    /// 商品の識別子は `packageType` から作るため、`packageType` が同じなら同じ識別子になる。
    func makeDeveloperMenuFakePurchasePackage(
        packageType: PackageType,
        localizedPriceString: String,
        price: Decimal,
        subscriptionPeriod: SubscriptionPeriod?,
        trialPeriod: SubscriptionPeriod?
    ) -> Package {
        Package(
            identifier: "fake_package_\(packageType.rawValue)",
            packageType: packageType,
            storeProduct: TestStoreProduct(
                localizedTitle: "偽の商品 \(packageType.rawValue)",
                price: price,
                currencyCode: "JPY",
                localizedPriceString: localizedPriceString,
                productIdentifier: "fake_product_\(packageType.rawValue)",
                productType: subscriptionPeriod == nil ? .nonConsumable : .autoRenewableSubscription,
                localizedDescription: "開発者メニューの偽の購入が返す商品",
                subscriptionPeriod: subscriptionPeriod,
                introductoryDiscount: trialPeriod.map {
                    TestStoreProductDiscount(
                        identifier: "fake_trial_\(packageType.rawValue)",
                        price: 0,
                        localizedPriceString: "¥0",
                        paymentMode: .freeTrial,
                        subscriptionPeriod: $0,
                        numberOfPeriods: 1,
                        type: .introductory
                    )
                },
                locale: Locale(identifier: "ja_JP")
            ).toStoreProduct(),
            offeringIdentifier: "fake_offering",
            webCheckoutUrl: nil
        )
    }
#endif
