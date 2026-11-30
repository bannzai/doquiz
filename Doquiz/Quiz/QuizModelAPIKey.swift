import Foundation
import Security

/// 問いを作るモデルの API キーを置く、Keychain の service。キーはこの service の下に、モデルごと (account が `QuizGenerationModel` の生の値) に 1 つずつ置く。
///
/// キーは開発者メニューで入れて端末の Keychain にだけ置き、リポジトリ・ビルド設定・CI には置かない (https://github.com/bannzai/doquiz/issues/113 )。
nonisolated let quizModelAPIKeyKeychainService = "app.bannzai.doquiz.quizModelAPIKey"

/// API キーの Keychain の操作が失敗したことを表す error。API キーの値は持たない。
nonisolated struct QuizModelAPIKeyKeychainError: Error, Equatable, LocalizedError {
    /// Keychain の関数 (`SecItemAdd`・`SecItemUpdate`・`SecItemCopyMatching`・`SecItemDelete`) が返した結果のコード
    let status: OSStatus

    /// 開発者メニューに出す、失敗の説明 (結果のコードだけを持つ)
    var errorDescription: String? {
        "Keychain status \(status)"
    }
}

/// `enteredText` (API キーの入力欄に入れた文) から、前後の空白と改行を取り除いて、保存する API キーにして返す。
///
/// 貼り付けで付いた改行や空白が残ると、提供元の認証が通らないため。空白と改行だけの入力では空文字を返す。
nonisolated func quizModelAPIKey(enteredText: String) -> String {
    enteredText.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// `keychainService` の下で `quizGenerationModel` の API キーを指す、Keychain の検索の条件を返す。
private nonisolated func quizModelAPIKeyKeychainQuery(quizGenerationModel: QuizGenerationModel, keychainService: String) -> [CFString: Any] {
    [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: keychainService,
        kSecAttrAccount: quizGenerationModel.rawValue,
    ]
}

/// `quizGenerationModel` の API キー `apiKey` を、端末の Keychain の `keychainService` の下に保存する。前に保存したキーは上書きされる。
///
/// 同じ値を何度保存しても結果は同じ。保存できなかった時は `QuizModelAPIKeyKeychainError` を投げる。
nonisolated func saveQuizModelAPIKey(apiKey: String, quizGenerationModel: QuizGenerationModel, keychainService: String) throws {
    let query = quizModelAPIKeyKeychainQuery(quizGenerationModel: quizGenerationModel, keychainService: keychainService)
    switch SecItemAdd(
        query.merging([
            kSecValueData: Data(apiKey.utf8),
            // ThisDeviceOnly: 開発用のキーをほかの端末へ移さない (「Items with this attribute do not migrate to a new device.」
            // https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly )。
            // 問いを作るのは利用者が端末を操作している時のため、最初のロック解除の後に読めれば足りる。
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 } as CFDictionary,
        nil
    ) {
    case errSecSuccess:
        return
    case errSecDuplicateItem:
        let updateStatus = SecItemUpdate(query as CFDictionary, [kSecValueData: Data(apiKey.utf8)] as CFDictionary)
        guard updateStatus == errSecSuccess else {
            throw QuizModelAPIKeyKeychainError(status: updateStatus)
        }
    case let addStatus:
        throw QuizModelAPIKeyKeychainError(status: addStatus)
    }
}

/// `quizGenerationModel` の API キーを、端末の Keychain の `keychainService` の下から読んで返す。保存していない時は nil を返す。
///
/// 読めなかった時 (端末を起動してから一度もロックを解いていない時など) は `QuizModelAPIKeyKeychainError` を投げる。
nonisolated func loadQuizModelAPIKey(quizGenerationModel: QuizGenerationModel, keychainService: String) throws -> String? {
    var item: CFTypeRef?
    let status = SecItemCopyMatching(
        quizModelAPIKeyKeychainQuery(quizGenerationModel: quizGenerationModel, keychainService: keychainService).merging([
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ]) { $1 } as CFDictionary,
        &item
    )
    guard status != errSecItemNotFound else {
        return nil
    }
    guard status == errSecSuccess, let data = item as? Data else {
        throw QuizModelAPIKeyKeychainError(status: status)
    }
    return String(decoding: data, as: UTF8.self)
}

/// `quizGenerationModel` の API キーを、端末の Keychain の `keychainService` の下から消す。保存していない時に呼んでも何も起きない。
///
/// 消せなかった時は `QuizModelAPIKeyKeychainError` を投げる。
nonisolated func deleteQuizModelAPIKey(quizGenerationModel: QuizGenerationModel, keychainService: String) throws {
    let status = SecItemDelete(
        quizModelAPIKeyKeychainQuery(quizGenerationModel: quizGenerationModel, keychainService: keychainService) as CFDictionary
    )
    guard status == errSecSuccess || status == errSecItemNotFound else {
        throw QuizModelAPIKeyKeychainError(status: status)
    }
}
