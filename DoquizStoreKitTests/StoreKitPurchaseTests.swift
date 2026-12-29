import RevenueCat
import StoreKit
import StoreKitTest
import Testing

@testable import Doquiz

extension StoreKitTests {
    /// 配るアプリが購入に使う `RevenueCatPurchaseService` で、購入・トライアルの開始・購入の復元・購入の取り消しを、偽の購入を使わずに確かめる。
    ///
    /// 購入は `Doquiz.storekit` の商品で StoreKit が処理し、RevenueCat のサーバーがその購入を確かめて entitlement を付ける。
    /// iOS 27.3 より前の iOS Simulator では、先に `StoreKitProductTests` を別のプロセスで動かす (理由は `StoreKitProductTests` のコメント)。
    @Suite(.timeLimit(storeKitTestTimeLimit))
    struct StoreKitPurchaseTests {
        /// 利用者に出す商品のうち、種類が `packageType` のものを返す。
        private func package(packageType: PackageType) async throws -> Package {
            try #require(try await RevenueCatPurchaseService().packages().first { $0.packageType == packageType })
        }

        /// `stateUpdates` に次に流れる `purchaseState` を返す。流れないまま stream が終わった時は nil を返し、終わらない時は suite の時間の上限で落ちる。
        private func firstUpdate(
            stateUpdates: inout AsyncStream<PurchaseState>.AsyncIterator,
            purchaseState: PurchaseState
        ) async -> PurchaseState? {
            while let state = await stateUpdates.next(isolation: #isolation) {
                if state == purchaseState {
                    return state
                }
            }
            return nil
        }

        /// 購入の結果・端末に残る購入の情報・RevenueCat のサーバーの記録の 3 つがトライアル中になる。
        @Test(arguments: [PackageType.monthly, .annual])
        func 月額か年額を購入するとトライアルが始まりトライアルの対象から外れる(packageType: PackageType) async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()
            #expect(try await RevenueCatPurchaseService().state() == .notPurchased)
            let package = try await package(packageType: packageType)

            #expect(try await RevenueCatPurchaseService().purchase(package: package) == .inTrial)

            #expect(try await RevenueCatPurchaseService().state() == .inTrial)
            // `state()` は端末に残っている購入の情報を返すため、RevenueCat のサーバーにも購入が記録されたことを、取り直して確かめる。
            #expect(
                purchaseState(
                    premiumEntitlementInfo: try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent)
                        .entitlements[revenueCatPremiumEntitlementIdentifier]
                ) == .inTrial
            )
            #expect(await RevenueCatPurchaseService().introEligibilityStatuses(packages: [package]) == [package: .ineligible])
        }

        /// トライアルが付かない商品のため、トライアル中を経ずに購入済みになる。
        @Test
        func 買い切りを購入すると購入済みになる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()

            #expect(try await RevenueCatPurchaseService().purchase(package: try await package(packageType: .lifetime)) == .purchased)

            #expect(try await RevenueCatPurchaseService().state() == .purchased)
        }

        /// 購入の確認の画面は出さず、利用者が取り消した時の error を StoreKit に返させる。取り消しは error として投げられない。
        @Test
        func 購入を取り消すと購入していないままになる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()
            try await session.setSimulatedError(.generic(.userCancelled), forAPI: .purchase)

            #expect(try await RevenueCatPurchaseService().purchase(package: try await package(packageType: .monthly)) == .notPurchased)

            #expect(session.allTransactions().isEmpty)
            #expect(try await RevenueCatPurchaseService().state() == .notPurchased)
        }

        /// 保護者の承認を待つ間は保留の error になり、承認されると、画面を開いたままでも購入の状態の知らせ (`stateUpdates`) でトライアル中に変わる。
        @Test
        func 承認を待つ購入は保留になり承認されるとトライアル中に変わる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            session.askToBuyEnabled = true
            try await startAsNewRevenueCatCustomer()

            await #expect(throws: PurchasePendingError.self) {
                try await RevenueCatPurchaseService().purchase(package: try await package(packageType: .monthly))
            }
            var stateUpdates = RevenueCatPurchaseService().stateUpdates().makeAsyncIterator()
            #expect(await stateUpdates.next() == .notPurchased)

            try session.approveAskToBuyTransaction(
                identifier: try #require(session.allTransactions().first { $0.pendingAskToBuyConfirmation }).identifier
            )

            #expect(await firstUpdate(stateUpdates: &stateUpdates, purchaseState: .inTrial) == .inTrial)
            #expect(try await RevenueCatPurchaseService().state() == .inTrial)
        }

        /// 別の端末で購入した時のように、購入の画面を通らずに Apple Account に購入が足されると、画面を開いたままでも購入の状態の知らせで購入済みに変わる。
        @Test
        func アプリの外で購入されると購入済みに変わる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()
            var stateUpdates = RevenueCatPurchaseService().stateUpdates().makeAsyncIterator()
            #expect(await stateUpdates.next() == .notPurchased)

            _ = try await session.buyProduct(identifier: try await package(packageType: .lifetime).storeProduct.productIdentifier)

            #expect(await firstUpdate(stateUpdates: &stateUpdates, purchaseState: .purchased) == .purchased)
            #expect(try await RevenueCatPurchaseService().state() == .purchased)
        }

        /// 期間が終わると、購入の情報を取り直した時の知らせで、購入していない状態に変わる。
        ///
        /// RevenueCat のサーバーは期間の終わりを購入の情報に書かれた日時で決めるため、`expireSubscription` ではなく、期間を 30 秒に縮めて終わりを待つ
        /// (`expireSubscription` の後は、取り直してもトライアル中のままだった。2026-12-29 に CI の iOS 27.0 の Simulator で実測)。
        @Test
        func サブスクリプションの期間が終わると購入していない状態に変わる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            session.timeRate = .oneRenewalEveryThirtySeconds
            try await startAsNewRevenueCatCustomer()
            #expect(try await RevenueCatPurchaseService().purchase(package: try await package(packageType: .monthly)) == .inTrial)
            var stateUpdates = RevenueCatPurchaseService().stateUpdates().makeAsyncIterator()
            #expect(await stateUpdates.next() == .inTrial)

            try session.disableAutoRenewForTransaction(identifier: try #require(session.allTransactions().first).identifier)
            // 縮めた期間の 30 秒に、この Mac と RevenueCat のサーバーの時計のずれと通信の余裕として 5 秒を足した
            try await Task.sleep(for: .seconds(35))
            _ = try await Purchases.shared.syncPurchases()

            #expect(await firstUpdate(stateUpdates: &stateUpdates, purchaseState: .notPurchased) == .notPurchased)
            #expect(try await RevenueCatPurchaseService().state() == .notPurchased)
        }

        /// アプリを入れ直すと、端末の Apple Account の購入の履歴は残り、RevenueCat の匿名の利用者は新しくなる。
        @Test
        func アプリを入れ直しても購入を復元できる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()
            _ = try await RevenueCatPurchaseService().purchase(package: try await package(packageType: .lifetime))
            try await startAsNewRevenueCatCustomer()
            #expect(try await RevenueCatPurchaseService().state() == .notPurchased)

            #expect(try await RevenueCatPurchaseService().restore() == .purchased)

            #expect(try await RevenueCatPurchaseService().state() == .purchased)
        }

        /// 復元する購入が無いことは、error として投げられない。
        @Test
        func 購入したことが無い利用者は復元しても購入していないままになる() async throws {
            let session = try startStoreKitTestSession()
            defer { withExtendedLifetime(session) {} }
            try await startAsNewRevenueCatCustomer()

            #expect(try await RevenueCatPurchaseService().restore() == .notPurchased)
        }
    }
}
