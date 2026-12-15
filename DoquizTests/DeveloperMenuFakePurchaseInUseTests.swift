#if DEBUG
    import Testing
    @testable import Doquiz

    /// アプリの画面が使う偽の購入 (`developerMenuFakePurchaseServiceInUse(behavior:)`) を、画面をまたいで 1 つに保つことを確かめる。
    ///
    /// 確かめる値はアプリの中で 1 つしかないため、テストを並べて動かさない (`.serialized`)。
    @MainActor @Suite(.serialized) struct DeveloperMenuFakePurchaseInUseTests {
        /// 同じ動きで 2 回取り出した偽の購入は同じもので、一方で購入した結果をもう一方から読める
        /// (ホームで購入した後に、本の画面が購入済みとして読書を始めるかを決める場面)。
        @Test func 同じ動きの間は1つの偽の購入を使い回し購入した結果をほかから読める() async throws {
            discardDeveloperMenuFakePurchaseServiceInUse()
            let purchasingScreenPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            #expect(try await purchasingScreenPurchaseService.purchase(package: makeDeveloperMenuFakePurchasePackages()[0]) == .inTrial)

            let otherScreenPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            #expect(otherScreenPurchaseService === purchasingScreenPurchaseService)
            #expect(try await otherScreenPurchaseService.state() == .inTrial)
        }

        /// 違う動きで取り出すと、その動きで新しく作った偽の購入を返す。前の動きに戻した時も、前に購入した状態を引き継がない。
        @Test func 違う動きで取り出すと新しく作り前の購入の状態を引き継がない() async throws {
            discardDeveloperMenuFakePurchaseServiceInUse()
            let returnsPackagesPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            _ = try await returnsPackagesPurchaseService.purchase(package: makeDeveloperMenuFakePurchasePackages()[0])

            let purchasedBehaviorPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .purchased)
            #expect(purchasedBehaviorPurchaseService !== returnsPackagesPurchaseService)
            #expect(try await purchasedBehaviorPurchaseService.state() == .purchased)

            let returnsPackagesAgainPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            #expect(returnsPackagesAgainPurchaseService !== returnsPackagesPurchaseService)
            #expect(try await returnsPackagesAgainPurchaseService.state() == .notPurchased)
        }

        /// 開発者メニューで動きを切り替えた時に捨てると、同じ動きでも新しく作り、購入していない初めの状態から始まる
        /// (切り替えを一巡させて同じ動きに戻した場面)。
        @Test func 捨てた後は同じ動きでも購入していない初めの状態から始まる() async throws {
            discardDeveloperMenuFakePurchaseServiceInUse()
            let purchasedPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            _ = try await purchasedPurchaseService.purchase(package: makeDeveloperMenuFakePurchasePackages()[0])

            discardDeveloperMenuFakePurchaseServiceInUse()

            let newPurchaseService = developerMenuFakePurchaseServiceInUse(behavior: .returnsPackages)
            #expect(newPurchaseService !== purchasedPurchaseService)
            #expect(try await newPurchaseService.state() == .notPurchased)
        }
    }
#endif
