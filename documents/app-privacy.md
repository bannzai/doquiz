# App Privacy (App Store の「App のプライバシー」) の回答

回答の正は `fastlane/app_privacy_details.json`。App Store Connect への適用と publish は、申請の時に appstore-app-privacy skill (bannzai/castle) で行う。この文書は、回答をそう決めた根拠を残す。

## 回答

| category | purposes | data_protections | 由来 |
| --- | --- | --- | --- |
| `PURCHASE_HISTORY` | `ANALYTICS`・`APP_FUNCTIONALITY` | `DATA_NOT_LINKED_TO_YOU` | RevenueCat の SDK が送る購入の履歴 |

## 根拠 (2026-11-28 の main で確認)

- 提供者と提供者の委託先へデータを送る経路は RevenueCat の SDK だけ (Apple の Private Cloud Compute へ本文を送ることは下の「読書の本文・問い・回答」の項目)。`git grep -n -I -i -E 'URLSession|Analytics|Firebase|Crashlytics|Sentry|appUserID|logIn\(|Purchases\.configure|ATTrackingManager|IDFA' origin/main -- Doquiz` に出る送信の経路は `Doquiz/Purchase/RevenueCatPurchaseService.swift` の `Purchases.configure(withAPIKey:)` の 1 件で、依存の package も RevenueCat だけ (`Doquiz.xcodeproj/project.pbxproj`)
- `PURCHASE_HISTORY` の purposes: RevenueCat の文書 ( https://www.revenuecat.com/docs/platform-resources/apple-platform-resources/apple-app-privacy ) が、購入の履歴に Analytics と App Functionality の両方を最低の要件としている
- `DATA_NOT_LINKED_TO_YOU`: 利用者の ID を RevenueCat に渡していない (`Purchases.logIn`・`appUserID` の指定が無く、RevenueCat が作る匿名の ID のまま)。アカウントの機能も無い
- 読書の本文・問い・回答: 端末の中にだけ保存し、提供者のサーバーへ送らず CloudKit でも同期しない (`documents/adr/0003-allow-private-cloud-compute.md`)。配るビルドのクイズの生成と判定は、PCC を使える時は Apple の Private Cloud Compute に本文・問い・回答を送って行い、使えない時は端末内のモデルで行う (2026-12-16 から。 https://github.com/bannzai/doquiz/issues/196 )。PCC に送る分も、提供者と提供者の委託先が読めず、Apple は応答を返した後に保持しないと説明しているため ( https://security.apple.com/blog/private-cloud-compute/ の「no user data is retained in any form after the response is returned.」、2026-12-16 に確認)、Apple の定義「“Collect” refers to transmitting data off the device in a way that allows you and/or your third-party partners to access it for a period longer than what is necessary to service the transmitted request in real time.」と「You are not responsible for disclosing data collected by Apple.」( https://developer.apple.com/app-store/app-privacy-details/ 、2026-12-16 に確認) により収集に当たらないと判断し、回答に入れない
- 解析・クラッシュの収集・広告の SDK は入れていない。トラッキングはしない

## 見直す時

- 解析やクラッシュの収集の SDK を足した時、利用者の ID を RevenueCat に渡すようにした時、本文を Apple の外へ送るようにした時 (配るビルドで Claude を使う時等) は、回答を見直す (appstore-app-privacy skill の `references/sdk_privacy_answers.md`「構成が変わったら見直す点」)
