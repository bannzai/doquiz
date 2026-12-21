import CoreGraphics
import DeviceCheck
import Foundation

#if os(macOS)
    import Security
#endif

/// 開発者メニューで選んだ、問いを作る時の入力 (`QuizGenerationInput` の生の値) を保存する、UserDefaults のキー。
let developerMenuQuizGenerationInputKey = "developerMenuQuizGenerationInput"

/// 開発者メニューで選んだ、問いを作るモデル (`QuizGenerationModel` の生の値) を保存する、UserDefaults のキー。
let developerMenuQuizGenerationModelKey = "developerMenuQuizGenerationModel"

/// 問いを作る時にモデルに渡す、今回の読書の入力。選べる入力の一覧は、この enum の case だけに置く。
///
/// 生の値は、開発者メニューで選んだ入力の保存 (`developerMenuQuizGenerationInputKey`) に書くため、変えない。
nonisolated enum QuizGenerationInput: String, CaseIterable, Codable {
    /// 画面の画像から文字を読み取った (OCR) ページの本文の文字列。配るビルドはこれだけを使う
    case pageText
    /// 取り込んだページの画像。画像はメモリの中にだけ置き、保存データに書かない
    case pageImage
}

/// 問いを作り、穴埋めと記述の答えを判定するモデル。選べるモデルの一覧は、この enum の case だけに置く。
///
/// 生の値は、開発者メニューで選んだモデルの保存 (`developerMenuQuizGenerationModelKey`) に書くため、変えない。
nonisolated enum QuizGenerationModel: String, CaseIterable {
    /// 端末内のモデル (Foundation Models の `SystemLanguageModel.default`)。配るビルドは、Claude も PCC も使えない時と、どちらも上限・通信などで失敗した時に使う
    case onDevice
    /// Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`)。
    /// 配るビルドは、Claude を使えない時と、Claude が上限・通信などで失敗した時に使う。選ぶと、本文か画像が Apple のサーバーへ送られる
    case privateCloudCompute
    /// OpenAI のモデル (開発者メニューで保存した API キーで使う)。選ぶと、本文が OpenAI のサーバーへ送られる
    case openAI
    /// Gemini のモデル (開発者メニューで保存した API キーで使う)。選ぶと、本文が Google のサーバーへ送られる
    case gemini
    /// Claude の Haiku (API キーを持たず、App Attest で呼ぶ。`claudeUnavailableReason`)。配るビルドは、使える時にこれを使う (owner の 2026-12-20 の決定)。選ぶと、本文が Anthropic のサーバーへ送られる
    case claudeHaiku
    /// Claude の Opus (API キーを持たず、App Attest で呼ぶ。`claudeUnavailableReason`)。質の高い方として比べる。選ぶと、本文が Anthropic のサーバーへ送られる
    case claudeOpus
}

/// 開発者メニューとクイズの画面に出す、入力 `quizGenerationInput` の名前を返す。
func quizGenerationInputLabel(quizGenerationInput: QuizGenerationInput) -> String {
    switch quizGenerationInput {
    case .pageText:
        "本文の文字列"
    case .pageImage:
        "ページの画像"
    }
}

/// 開発者メニューとクイズの画面に出す、モデル `quizGenerationModel` の名前を返す。
func quizGenerationModelLabel(quizGenerationModel: QuizGenerationModel) -> String {
    switch quizGenerationModel {
    case .onDevice:
        "端末内のモデル"
    case .privateCloudCompute:
        "PCC"
    case .openAI:
        "OpenAI"
    case .gemini:
        "Gemini"
    case .claudeHaiku:
        "Claude Haiku"
    case .claudeOpus:
        "Claude Opus"
    }
}

/// クイズの画面に出す、問いを作った入力とモデルの組み合わせの文を返す (例: 「本文の文字列 × 端末内のモデル」)。
func quizGenerationLabel(quizGenerationInput: QuizGenerationInput, quizGenerationModel: QuizGenerationModel) -> String {
    quizGenerationInputLabel(quizGenerationInput: quizGenerationInput) + " × "
        + quizGenerationModelLabel(quizGenerationModel: quizGenerationModel)
}

/// `quizGenerationModel` のモデルを使うのに、開発者メニューで保存する API キーが要るかを返す。
/// Claude はアプリに API キーを置かず App Attest で呼ぶため、要らない (owner の決定。`documents/DIRECTION.md` の 2026-12-14 19:59 の行)。
func usesAPIKey(quizGenerationModel: QuizGenerationModel) -> Bool {
    switch quizGenerationModel {
    case .onDevice, .privateCloudCompute, .claudeHaiku, .claudeOpus:
        false
    case .openAI, .gemini:
        true
    }
}

/// このビルドに、開発者メニューの全部の切り替え (問いの作り方を選ぶ唯一の場所) があるか。開発用のビルド (DEBUG) だけ true。
///
/// TestFlight で配ったビルドにも開発者メニューの入口は出るが、中はフィードバックの切り替えだけで、この値は false
/// (`showsDeveloperMenu`。`documents/DIRECTION.md`「決めたこと」の 2026-12-13 の行)。
var hasDeveloperMenu: Bool {
    #if DEBUG
        true
    #else
        false
    #endif
}

/// 問いを作る時に使う入力とモデルと、そのモデルが上限・通信などで失敗した時 (`isModelServiceFailure`) に作り直すモデル (使う順。作り直さない時は空) を返す。
///
/// `storedInput` と `storedModel` は開発者メニューで選んで保存した値 (選んでいない時は nil)。
/// `releasedQuizGenerationModels` は配るビルドで使うモデルと作り直すモデル (同じ名前の関数が返す値)。
/// `hasAgreedToScreenCapture` は、本文を Anthropic と Apple のサーバーへ送ることがあると書いた今の同意の説明 (`ScreenCaptureConsentView`) に同意済みか。
///
/// `hasDeveloperMenu` が false の時 (配るビルド) は、保存した値を見ずに本文の文字列を返す
/// (開発者メニューのあるビルドで OpenAI などを選んだ端末に、配るビルドを上書きで入れた時に、同意の説明に書いていない送り先へ本文を送らないため。
/// `documents/adr/0005-use-claude-haiku-in-released-build.md`)。モデルは、同意済みの時は `releasedQuizGenerationModels`、同意していない時は端末内のモデルだけにする
/// (前の版の「Apple の外のサーバーには送りません」の説明に同意した端末で、新しい説明に同意する前の履歴の答え直しから本文と回答を送らないため。
/// `documents/DIRECTION.md` の 2026-12-17 の行)。
///
/// 開発者メニューのあるビルドで選んでいない値は、本文の文字列と端末内のモデルにする (選べるようにする前の作り方を変えないため)。
/// 開発者メニューのあるビルドは作り直さない (開発者メニューで選んだモデルの失敗は、どの組み合わせで作った問いかが表示と食い違わないよう、
/// 失敗としてクイズの画面に出すため。`documents/DIRECTION.md` の 2026-11-30 の行)。
func quizGenerationSelection(
    storedInput: QuizGenerationInput?,
    storedModel: QuizGenerationModel?,
    hasDeveloperMenu: Bool,
    releasedQuizGenerationModels: (model: QuizGenerationModel, fallbackModels: [QuizGenerationModel]),
    hasAgreedToScreenCapture: Bool
) -> (input: QuizGenerationInput, model: QuizGenerationModel, fallbackModels: [QuizGenerationModel]) {
    guard hasDeveloperMenu else {
        return hasAgreedToScreenCapture
            ? (input: .pageText, model: releasedQuizGenerationModels.model, fallbackModels: releasedQuizGenerationModels.fallbackModels)
            : (input: .pageText, model: .onDevice, fallbackModels: [])
    }
    return (input: storedInput ?? .pageText, model: storedModel ?? .onDevice, fallbackModels: [])
}

/// 配るビルドで問いを作り、穴埋めと記述の答えを判定するモデルと、そのモデルが上限・通信などで失敗した時に作り直すモデル (使う順) を返す。
/// Claude Haiku・PCC・端末内のモデルの順で、使えるものだけを使う (owner の 2026-12-20 の決定。`documents/adr/0005-use-claude-haiku-in-released-build.md`)。
///
/// `isClaudeAvailable` は Claude を App Attest で呼べるか (`currentClaudeUnavailableReason` が nil か)、
/// `hasEntitlement` はこのビルドに PCC の entitlement が付いているか、`isPrivateCloudComputeLanguageModelAvailable` は
/// `PrivateCloudComputeLanguageModel` の `isAvailable`、`isOnDeviceModelAvailable` は端末内のモデルが使えるか (Apple Intelligence が
/// 切られている時・端末が対応していない時は false)。端末内のモデルが使えない時は Claude と PCC も使わない
/// (最後に作り直す先が端末内のモデルで、読書を始められる端末を変えないため。`documents/DIRECTION.md` の 2026-12-21 の行)。
nonisolated func releasedQuizGenerationModels(
    isClaudeAvailable: Bool,
    hasEntitlement: Bool,
    isPrivateCloudComputeLanguageModelAvailable: Bool,
    isOnDeviceModelAvailable: Bool
) -> (model: QuizGenerationModel, fallbackModels: [QuizGenerationModel]) {
    guard isOnDeviceModelAvailable else {
        return (model: .onDevice, fallbackModels: [])
    }
    let isPrivateCloudComputeUsable = isPrivateCloudComputeAvailable(
        hasEntitlement: hasEntitlement,
        isLanguageModelAvailable: isPrivateCloudComputeLanguageModelAvailable
    )
    if isClaudeAvailable {
        return (model: .claudeHaiku, fallbackModels: isPrivateCloudComputeUsable ? [.privateCloudCompute, .onDevice] : [.onDevice])
    }
    return isPrivateCloudComputeUsable
        ? (model: .privateCloudCompute, fallbackModels: [.onDevice])
        : (model: .onDevice, fallbackModels: [])
}

/// 入力 `quizGenerationInput` とモデル `quizGenerationModel` の組み合わせで問いを作れない理由を返す。作れる時は nil。
///
/// `isModelAvailable` はモデルが今使えるか (端末内のモデルと PCC はモデルが返す使えるか、OpenAI・Gemini は API キーを保存しているか、Claude は App Attest で呼べるか)。
/// `acceptsImages` はモデルが画像を受け付けると宣言しているか (Foundation Models の `LanguageModelCapabilities` の `vision`)。
/// 開発者メニュー (選べるか) と問いを作る処理 (作る前の確かめ) が同じこの関数で決める。
func quizGenerationUnavailableReason(
    quizGenerationInput: QuizGenerationInput,
    quizGenerationModel: QuizGenerationModel,
    isModelAvailable: Bool,
    acceptsImages: Bool
) -> String? {
    guard isModelAvailable else {
        switch quizGenerationModel {
        case .onDevice:
            return "端末内のモデルが使えない"
        case .privateCloudCompute:
            return privateCloudComputeUnavailableReason(hasEntitlement: hasEntitlement(entitlementName: privateCloudComputeEntitlementName))
        case .openAI, .gemini:
            return "API キーが保存されていない"
        case .claudeHaiku, .claudeOpus:
            return claudeModelUnavailableReason(claudeUnavailableReason: currentClaudeUnavailableReason())
        }
    }
    guard quizGenerationInput == .pageText || acceptsImages else {
        return imagesNotAcceptedReason
    }
    return nil
}

/// PCC を使うために Apple が付ける entitlement の名前 ( https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute )
nonisolated let privateCloudComputeEntitlementName = "com.apple.developer.private-cloud-compute"

/// iOS のビルドの署名に入れる entitlement の名前の一覧 (`Doquiz/Doquiz.entitlements` の鍵と同じ。合っていることは `QuizGenerationTests` が確かめる)。
/// iOS は自分の署名の entitlement を読む公開の API が無いため、ファイルの中身を固定値で持つ。
nonisolated let iOSEntitlementNames: Set<String> = [appAttestEntitlementName, privateCloudComputeEntitlementName]

/// このビルドに、`entitlementName` の entitlement が付いているかを返す。
///
/// macOS は動いているアプリの署名から読んだ値を `hasEntitlement(entitlementValue:)` で判定する。
/// iOS は `iOSEntitlementNames` に入っているかを返す。
nonisolated func hasEntitlement(entitlementName: String) -> Bool {
    #if os(macOS)
        // 署名を読めない時は、署名にその鍵が無い時 (nil) と同じく付いていないとする
        return hasEntitlement(entitlementValue: SecTaskCreateFromSelf(nil).flatMap { SecTaskCopyValueForEntitlement($0, entitlementName as CFString, nil) })
    #else
        return iOSEntitlementNames.contains(entitlementName)
    #endif
}

/// 署名から読んだ entitlement の値 `entitlementValue` (`SecTaskCopyValueForEntitlement` の戻り値) から、その entitlement が付いているかを返す。
///
/// 鍵が無い時 (nil) と値が false の時は付いていないとし、それ以外 (true と、Bool でない値) は付いているとする
/// (PCC は Bool、App Attest は環境の名前の文字列を値に持つため。付いていない entitlement で問いを作ると失敗する)。
nonisolated func hasEntitlement(entitlementValue: Any?) -> Bool {
    entitlementValue.map { $0 as? Bool != false } ?? false
}

/// PCC で問いを作れるかを返す。`hasEntitlement` はこのビルドに PCC の entitlement が付いているか、`isLanguageModelAvailable` は `PrivateCloudComputeLanguageModel` の `isAvailable`。
///
/// `isAvailable` は entitlement が無くても true を返し、問いを作る時に失敗するため (品質チェックのアプリで実測。`documents/quality-check-macos.md`)、両方を見る。
nonisolated func isPrivateCloudComputeAvailable(hasEntitlement: Bool, isLanguageModelAvailable: Bool) -> Bool {
    hasEntitlement && isLanguageModelAvailable
}

/// PCC が使えない理由を返す。`hasEntitlement` はこのビルドに PCC を使う entitlement が付いているか。
nonisolated func privateCloudComputeUnavailableReason(hasEntitlement: Bool) -> String {
    hasEntitlement ? "PCC が使えない" : "PCC を使う許可 (entitlement) がこのビルドに付いていない"
}

/// Claude を App Attest で呼ぶ時の client ID を入れている、Info.plist のキー。
///
/// 値はビルド設定 `CLAUDE_APP_ATTEST_CLIENT_ID` (`Doquiz.xcconfig` と git 管理外の `Secrets.xcconfig`) からビルド時に入る。
/// owner の指示で secret として扱い、値をリポジトリに置かない ( https://github.com/bannzai/doquiz/issues/195#issuecomment-7718012030 )
nonisolated let claudeAppAttestClientIDInfoDictionaryKey = "CLAUDE_APP_ATTEST_CLIENT_ID"

/// Info.plist から読んだ値 `infoDictionaryValue` から、Claude を App Attest で呼ぶ時の client ID を返す。
///
/// 値が無い時・文字列でない時・空の時 (`Secrets.xcconfig` が無いか、値を入れずに書き出したビルド) は nil を返す。
nonisolated func claudeAppAttestClientIDFromInfoDictionary(infoDictionaryValue: Any?) -> String? {
    guard let clientID = infoDictionaryValue as? String, !clientID.isEmpty else {
        return nil
    }
    return clientID
}

/// このビルドの、Claude を App Attest で呼ぶ時の client ID。owner が Claude Console で `app.bannzai.doquiz` の app integration を作って決まる値
/// ( https://github.com/anthropics/ClaudeForFoundationModels の README の「`.appAttest` needs three things」)。nil の間は Claude を選べない
nonisolated let claudeAppAttestClientID: String? = claudeAppAttestClientIDFromInfoDictionary(
    infoDictionaryValue: Bundle.main.object(forInfoDictionaryKey: claudeAppAttestClientIDInfoDictionaryKey)
)

/// App Attest を使うために付ける entitlement の名前 ( https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.devicecheck.appattest-environment )
nonisolated let appAttestEntitlementName = "com.apple.developer.devicecheck.appattest-environment"

/// Claude を App Attest で呼べない理由を返す。呼べる時は nil。
///
/// `clientID` は Claude Console で作った client ID (無い時は nil)、`hasEntitlement` はこのビルドに App Attest の entitlement が付いているか、
/// `isAppAttestSupported` はこの端末が App Attest を使えるか (`DCAppAttestService.shared.isSupported`。simulator では false)。
/// 3 つのどれかが欠けると、問いを作る時に認証で失敗するため、選べなくする
nonisolated func claudeUnavailableReason(clientID: String?, hasEntitlement: Bool, isAppAttestSupported: Bool) -> String? {
    guard clientID != nil else {
        return "Claude を呼ぶ client ID (App Attest) がまだ無い"
    }
    guard hasEntitlement else {
        return "App Attest を使う許可 (entitlement) がこのビルドに付いていない"
    }
    guard isAppAttestSupported else {
        return "この端末は App Attest を使えない"
    }
    return nil
}

/// Claude のモデルが使えないと渡された時に出す理由を返す。`claudeUnavailableReason` は App Attest で呼べない理由 (呼べる時は nil)。
///
/// 呼ぶための条件がそろっていても使えないと渡された時 (呼び出し側が別の理由で使えないと決めた時) は、理由を特定できないため一般の文にする
nonisolated func claudeModelUnavailableReason(claudeUnavailableReason: String?) -> String {
    claudeUnavailableReason ?? "Claude が使えない"
}

/// このビルドとこの端末で、Claude を App Attest で呼べない理由を返す。呼べる時は nil。
nonisolated func currentClaudeUnavailableReason() -> String? {
    claudeUnavailableReason(
        clientID: claudeAppAttestClientID,
        hasEntitlement: hasEntitlement(entitlementName: appAttestEntitlementName),
        isAppAttestSupported: DCAppAttestService.shared.isSupported
    )
}

/// 開発者メニューでモデルを選んだ後の入力を返す。`currentInput` は選ぶ前の入力、`acceptsImages` は選んだモデルが画像を受け付けると宣言しているか。
///
/// 画像の入力のまま画像を受け付けないモデルを選んだ時は、本文の文字列に切り替える (選んだ組み合わせを、作れる組み合わせに保つため)。
/// それ以外は選ぶ前の入力のままにする。
func quizGenerationInputAfterSelectingModel(currentInput: QuizGenerationInput, acceptsImages: Bool) -> QuizGenerationInput {
    currentInput == .pageImage && !acceptsImages ? .pageText : currentInput
}

/// 画像を受け付けないモデルで、画像の入力を選んだ時の、作れない理由。開発者メニューと問いを作る処理が同じ文を出す。
let imagesNotAcceptedReason = "このモデルは画像を受け付けない"

/// 選んだ入力とモデルの組み合わせで問いを作れないため、問いを作らなかったことを表す error。
nonisolated struct QuizGenerationUnavailableError: Error, LocalizedError {
    /// 作れない理由 (`quizGenerationUnavailableReason` が返した文)
    let reason: String

    /// クイズの画面に出す失敗の説明
    var errorDescription: String? {
        "選んだ問いの作り方を使えない (\(reason))"
    }
}

/// 画像の入力で問いを作る時に、ページの画像の数がページの本文の数と合わなかったことを表す error。
///
/// 数が合わない時は、本文と画像の対応がずれて引用の検査が別のページの本文で行われるため、問いを作らない。
nonisolated struct QuizPageImageCountMismatchError: Error, LocalizedError {
    /// ページの本文の数
    let pageTextCount: Int
    /// ページの画像の数
    let pageImageCount: Int

    /// クイズの画面に出す失敗の説明
    var errorDescription: String? {
        "ページの画像の数 (\(pageImageCount)) が ページの本文の数 (\(pageTextCount)) と合わない"
    }
}

/// 画像の入力で作る問い 1 問ごとに、問いの種類と、モデルに渡すページの位置 (`currentReadingPageTexts` の中の位置) を決めて返す。
///
/// - 問いの数は、本文の文字列の入力と同じく `questionCount(currentReadingCharacterCount:)` で決める (同じ読書で 2 つの入力を比べられるようにするため)。
///   今回の読書の本文が空か、`questionKinds` が空なら空の配列を返す
/// - `questionKind` は `questionKinds` を先頭から順に繰り返して割り当てる
/// - ページの位置は、ページの数を問いの数で等分した区間の先頭。問いの数がページの数より多い時は、同じページを続けて使う
func planPageImageQuestions(
    currentReadingPageTexts: [String],
    questionKinds: [QuestionKind]
) -> [(questionKind: QuestionKind, pageIndex: Int)] {
    guard !questionKinds.isEmpty, !currentReadingPageTexts.isEmpty else {
        return []
    }
    let plannedQuestionCount = questionCount(
        currentReadingCharacterCount: joinPageTexts(pageTexts: currentReadingPageTexts).count
    )
    return (0..<plannedQuestionCount).map { questionIndex in
        (
            questionKind: questionKinds[questionIndex % questionKinds.count],
            pageIndex: questionIndex * currentReadingPageTexts.count / plannedQuestionCount
        )
    }
}

/// ページを足して保存できた時に、続いている読書のページの画像 `currentReadingPageImages` に `capturedImage` を足すかを決め、足した後の画像を返す。
///
/// 読書を始めた時の入力 `quizGenerationInputAtReadingStart` がページの画像の時だけ足し、読んだ順に並べる。本文の文字列の時は画像を持たない
/// (取り込んだ画面の画像を、使わない時までメモリに持たないため。保存データには、どちらの時も書かない)。
func keptPageImages(
    currentReadingPageImages: [CGImage],
    capturedImage: CGImage,
    quizGenerationInputAtReadingStart: QuizGenerationInput
) -> [CGImage] {
    switch quizGenerationInputAtReadingStart {
    case .pageText:
        currentReadingPageImages
    case .pageImage:
        currentReadingPageImages + [capturedImage]
    }
}
