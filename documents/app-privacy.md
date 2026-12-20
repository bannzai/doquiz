# App Privacy (App Store の「App のプライバシー」) の回答

回答の正は `fastlane/app_privacy_details.json`。App Store Connect への適用と publish は、申請の時に appstore-app-privacy skill (bannzai/castle) で行う。この文書は、回答をそう決めた根拠を残す。

## 回答

| category | purposes | data_protections | 由来 |
| --- | --- | --- | --- |
| `OTHER_USER_CONTENT` | `APP_FUNCTIONALITY` | `DATA_LINKED_TO_YOU` | Claude で問いを作り判定する時に Anthropic へ送る本文・出題への希望の文・問い・回答 |
| `PURCHASE_HISTORY` | `ANALYTICS`・`APP_FUNCTIONALITY` | `DATA_NOT_LINKED_TO_YOU` | RevenueCat の SDK が送る購入の履歴 |

## 根拠

- 提供者の委託先へデータを送る経路は、RevenueCat の SDK (`Doquiz/Purchase/RevenueCatPurchaseService.swift` の `Purchases.configure(withAPIKey:)`) と、Claude を呼ぶ ClaudeForFoundationModels (`Packages/DoquizClaude`) の 2 つ。Apple の Private Cloud Compute へ送る分は下の項目
- `PURCHASE_HISTORY` の purposes: RevenueCat の文書 ( https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy ) が、購入の履歴に Analytics と App Functionality の両方を最低の要件としている
- `DATA_NOT_LINKED_TO_YOU`: 利用者の ID を RevenueCat に渡していない (`Purchases.logIn`・`appUserID` の指定が無く、RevenueCat が作る匿名の ID のまま)。アカウントの機能も無い
- `OTHER_USER_CONTENT`: 配るビルドのクイズの生成と判定は、Claude を使える時は Anthropic に本文・出題への希望の文・問い・回答を送って行う (2026-12-21 から。 https://github.com/bannzai/doquiz/issues/264 )。Anthropic は「For Anthropic API users, we automatically delete inputs and outputs on our backend within 30 days of receipt or generation」と説明し、利用ポリシー違反と判定した時は最長 2 年保持する ( https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data 、2026-12-21 に確認)。Apple の定義「“Collect” refers to transmitting data off the device in a way that allows you and/or your third-party partners to access it for a period longer than what is necessary to service the transmitted request in real time.」( https://developer.apple.com/app-store/app-privacy-details/ 、2026-12-21 に確認) の、依頼に応えるのに要るより長い保持に当たるため、収集として回答する。種別は、同じページの「Mark "Other User Content" to represent generic free form text fields」により「その他のユーザーコンテンツ」にする
- `OTHER_USER_CONTENT` の `APP_FUNCTIONALITY`: 問いの作成と判定だけに使う。Anthropic の商用の規約は「Anthropic may not train models on Customer Content from Services.」と定める ( https://www.anthropic.com/legal/commercial-terms 、2026-12-21 に確認)
- `OTHER_USER_CONTENT` の `DATA_LINKED_TO_YOU`: アカウントも利用者の ID も渡さないが、App Attest の鍵はインストールごとに Anthropic へ登録され、依頼にはその鍵から得た認証の値が付く (ClaudeForFoundationModels の `AppAttestSession.swift`)。Anthropic が依頼を同じ端末のものと結び付けずに保持するかは確かめられていないため、少なく申告しない側に倒す
- 読書の本文・問い・回答の保存: 端末の中にだけ保存し、提供者のサーバーへ送らず CloudKit でも同期しない (`documents/adr/0005-use-claude-haiku-in-released-build.md`)
- Apple の Private Cloud Compute (PCC) へ送る本文・問い・回答: Claude を使えず PCC を使える時に送る。提供者と提供者の委託先が読めず、Apple は応答を返した後に保持しないと説明しているため ( https://security.apple.com/blog/private-cloud-compute/ の「no user data is retained in any form after the response is returned.」、2026-12-16 に確認)、Apple の定義「“Collect” refers to transmitting data off the device in a way that allows you and/or your third-party partners to access it for a period longer than what is necessary to service the transmitted request in real time.」と「You are not responsible for disclosing data collected by Apple.」( https://developer.apple.com/app-store/app-privacy-details/ 、2026-12-16 に確認) により収集に当たらないと判断し、回答に入れない
- 解析・クラッシュの収集・広告の SDK は入れていない。トラッキングはしない

## 見直す時

- 解析やクラッシュの収集の SDK を足した時、利用者の ID を RevenueCat に渡すようにした時、本文を送る先を足した時は、回答を見直す (appstore-app-privacy skill の `references/sdk_privacy_answers.md`「構成が変わったら見直す点」)
