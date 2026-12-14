import Foundation
import Observation
import Security

/// 問いを作るモデルの API キーを置く、Keychain の service。キーはこの service の下に、提供元ごと (account が `QuizModelAPIKeyProvider` の生の値) に 1 つずつ置く。
///
/// キーは開発者メニューで入れて端末の Keychain にだけ置き、リポジトリ・ビルド設定・CI には置かない (https://github.com/bannzai/doquiz/issues/113 )。
let quizModelAPIKeyKeychainService = "app.bannzai.doquiz.quizModelAPIKey"

/// 問いを作るモデルの API キーの保存先。開発者メニューが読み書きし、本の画面が問いを作る時に読む。
///
/// アプリは端末の Keychain (`makeKeychainQuizModelAPIKeyStore`)、UI テストの起動とテストはメモリの中 (`makeInMemoryQuizModelAPIKeyStore`) に置く。
/// SwiftUI の environment で画面に渡すため class にしている (`Environment(_:)` は Observable の class を求める)。
@Observable
final class QuizModelAPIKeyStore {
    /// 提供元の API キーを読んで返す。保存していない時は nil を返し、読めなかった時は投げる。
    let load: (_ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> String?
    /// 提供元の API キーを保存する。前に保存したキーは上書きされる。同じ値を何度保存しても結果は同じ。保存できなかった時は投げる。
    let save: (_ apiKey: String, _ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> Void
    /// 提供元の API キーを消す。保存していない時に呼んでも何も起きない。消せなかった時は投げる。
    let delete: (_ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> Void

    /// 読み・保存・削除の 3 つの操作で保存先を作る。
    ///
    /// class には memberwise initializer が無いため書く。
    init(
        load: @escaping (_ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> String?,
        save: @escaping (_ apiKey: String, _ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> Void,
        delete: @escaping (_ quizModelAPIKeyProvider: QuizModelAPIKeyProvider) throws -> Void
    ) {
        self.load = load
        self.save = save
        self.delete = delete
    }

    /// モデルが使う提供元の API キーを読んで返す。API キーが要らないモデルでは nil。保存していない時と読めなかった時は nil を返す (読めないキーでは要求を送れないため、保存していない時と同じに扱う)。
    func loadedAPIKey(quizGenerationModel: QuizGenerationModel) -> String? {
        quizModelAPIKeyProvider(quizGenerationModel: quizGenerationModel).flatMap { (try? load($0)) ?? nil }
    }
}

/// API キーの Keychain の操作が失敗したことを表す error。API キーの値は持たない。
struct QuizModelAPIKeyKeychainError: Error, Equatable, LocalizedError {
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
func quizModelAPIKey(enteredText: String) -> String {
    enteredText.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// API キーを、Keychain の generic password の項目 (サービス `keychainService`・アカウントが提供元の生の値) に置く保存先を返す。
///
/// - `keychain` は読み・更新・追加の操作。既定は Security framework の関数 (アプリはこれを使う。CI の Simulator では Keychain を使えないため、テストだけが偽の操作を渡す)
/// - `deleteItem` は `SecItemDelete` と同じ契約の削除の操作。既定と偽の操作を渡す理由は `keychain` と同じ
/// - 保存する項目は `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` にする: 開発用のキーをほかの端末へ移さない
///   (「Items with this attribute do not migrate to a new device.」 https://developer.apple.com/documentation/security/ksecattraccessibleafterfirstunlockthisdeviceonly )。
///   問いを作るのは利用者が端末を操作している時のため、最初のロック解除の後に読めれば足りる
func makeKeychainQuizModelAPIKeyStore(
    keychainService: String,
    keychain: KeychainOperations = KeychainOperations(
        copyMatching: { SecItemCopyMatching($0, $1) },
        update: { SecItemUpdate($0, $1) },
        add: { SecItemAdd($0, nil) }
    ),
    deleteItem: @escaping (_ query: CFDictionary) -> OSStatus = { SecItemDelete($0) }
) -> QuizModelAPIKeyStore {
    /// `quizModelAPIKeyProvider` の API キーの項目を指す、Keychain の検索の条件を返す。
    func itemQuery(quizModelAPIKeyProvider: QuizModelAPIKeyProvider) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: quizModelAPIKeyProvider.rawValue,
        ]
    }
    return QuizModelAPIKeyStore(
        load: { quizModelAPIKeyProvider in
            var result: CFTypeRef?
            let status = keychain.copyMatching(
                itemQuery(quizModelAPIKeyProvider: quizModelAPIKeyProvider).merging([
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne,
                ]) { $1 } as CFDictionary,
                &result
            )
            guard status != errSecItemNotFound else {
                return nil
            }
            guard status == errSecSuccess, let data = result as? Data else {
                throw QuizModelAPIKeyKeychainError(status: status == errSecSuccess ? errSecDecode : status)
            }
            return String(decoding: data, as: UTF8.self)
        },
        save: { apiKey, quizModelAPIKeyProvider in
            switch keychain.add(
                itemQuery(quizModelAPIKeyProvider: quizModelAPIKeyProvider).merging([
                    kSecValueData as String: Data(apiKey.utf8),
                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                ]) { $1 } as CFDictionary
            ) {
            case errSecSuccess:
                return
            case errSecDuplicateItem:
                let updateStatus = keychain.update(
                    itemQuery(quizModelAPIKeyProvider: quizModelAPIKeyProvider) as CFDictionary,
                    [kSecValueData as String: Data(apiKey.utf8)] as CFDictionary
                )
                guard updateStatus == errSecSuccess else {
                    throw QuizModelAPIKeyKeychainError(status: updateStatus)
                }
            case let addStatus:
                throw QuizModelAPIKeyKeychainError(status: addStatus)
            }
        },
        delete: { quizModelAPIKeyProvider in
            let status = deleteItem(itemQuery(quizModelAPIKeyProvider: quizModelAPIKeyProvider) as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw QuizModelAPIKeyKeychainError(status: status)
            }
        }
    )
}

/// 端末の Keychain に触れず、メモリの中だけに API キーを置く保存先を返す。UI テストの起動とテストで使う。初めはどの提供元のキーも無い。
func makeInMemoryQuizModelAPIKeyStore() -> QuizModelAPIKeyStore {
    let storedAPIKeys = InMemoryQuizModelAPIKeys()
    return QuizModelAPIKeyStore(
        load: { storedAPIKeys.apiKeys[$0] },
        save: { storedAPIKeys.apiKeys[$1] = $0 },
        delete: { storedAPIKeys.apiKeys[$0] = nil }
    )
}

/// メモリの中だけに置いた API キー。`makeInMemoryQuizModelAPIKeyStore` の読み・保存・削除で同じ値を共有するための入れ物。
private final class InMemoryQuizModelAPIKeys {
    /// 提供元ごとの保存した API キー。最初は空 (まだどのキーも保存していないため)。
    var apiKeys: [QuizModelAPIKeyProvider: String] = [:]
}
