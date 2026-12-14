import CoreGraphics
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
    /// 端末内のモデル (Foundation Models の `SystemLanguageModel.default`)。配るビルドはこれだけを使う
    case onDevice
    /// Private Cloud Compute (Apple のサーバーで動く Apple のモデル。Foundation Models の `PrivateCloudComputeLanguageModel`)。
    /// 選ぶと、本文か画像が Apple のサーバーへ送られる
    case privateCloudCompute
    /// OpenAI のモデル (開発者メニューで保存した API キーで使う)。選ぶと、本文が OpenAI のサーバーへ送られる
    case openAI
    /// Gemini のモデル (開発者メニューで保存した API キーで使う)。選ぶと、本文が Google のサーバーへ送られる
    case gemini
    /// Claude の Haiku (開発者メニューで保存した API キーで使う)。値段の安い方として比べる。選ぶと、本文が Anthropic のサーバーへ送られる
    case claudeHaiku
    /// Claude の Opus (開発者メニューで保存した API キーで使う)。質の高い方として比べる。選ぶと、本文が Anthropic のサーバーへ送られる
    case claudeOpus
}

/// API キーを使うモデルの提供元。API キーは、モデルごとではなく提供元ごとに 1 つ持つ (Claude の 2 つのモデルは同じキーで使うため)。
///
/// 生の値は、API キーの Keychain の account に書くため、変えない。
nonisolated enum QuizModelAPIKeyProvider: String, CaseIterable {
    /// OpenAI
    case openAI
    /// Google の Gemini API
    case gemini
    /// Anthropic の Claude API
    case anthropic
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

/// 開発者メニューに出す、API キーの提供元 `quizModelAPIKeyProvider` の名前を返す。
func quizModelAPIKeyProviderLabel(quizModelAPIKeyProvider: QuizModelAPIKeyProvider) -> String {
    switch quizModelAPIKeyProvider {
    case .openAI:
        "OpenAI"
    case .gemini:
        "Gemini"
    case .anthropic:
        "Claude"
    }
}

/// クイズの画面に出す、問いを作った入力とモデルの組み合わせの文を返す (例: 「本文の文字列 × 端末内のモデル」)。
func quizGenerationLabel(quizGenerationInput: QuizGenerationInput, quizGenerationModel: QuizGenerationModel) -> String {
    quizGenerationInputLabel(quizGenerationInput: quizGenerationInput) + " × "
        + quizGenerationModelLabel(quizGenerationModel: quizGenerationModel)
}

/// `quizGenerationModel` のモデルを使うのに要る API キーの提供元を返す。API キーが要らないモデルでは nil。
nonisolated func quizModelAPIKeyProvider(quizGenerationModel: QuizGenerationModel) -> QuizModelAPIKeyProvider? {
    switch quizGenerationModel {
    case .onDevice, .privateCloudCompute:
        nil
    case .openAI:
        .openAI
    case .gemini:
        .gemini
    case .claudeHaiku, .claudeOpus:
        .anthropic
    }
}

/// このビルドに開発者メニュー (問いの作り方を選ぶ唯一の場所) があるか。
var hasDeveloperMenu: Bool {
    #if DEBUG
        true
    #else
        false
    #endif
}

/// 問いを作る時に使う入力とモデルを返す。
///
/// `storedInput` と `storedModel` は開発者メニューで選んで保存した値 (選んでいない時は nil)。
/// `hasDeveloperMenu` が false の時 (配るビルド) は、保存した値を見ずに、本文の文字列と端末内のモデルを返す
/// (開発者メニューのあるビルドで外部のモデルを選んだ端末に、配るビルドを上書きで入れた時に、本文を端末の外に出さないため。
/// `documents/adr/0003-allow-private-cloud-compute.md`)。
/// 開発者メニューのあるビルドで選んでいない値も、本文の文字列と端末内のモデルにする (選べるようにする前の作り方を変えないため)。
func quizGenerationSelection(
    storedInput: QuizGenerationInput?,
    storedModel: QuizGenerationModel?,
    hasDeveloperMenu: Bool
) -> (input: QuizGenerationInput, model: QuizGenerationModel) {
    guard hasDeveloperMenu else {
        return (input: .pageText, model: .onDevice)
    }
    return (input: storedInput ?? .pageText, model: storedModel ?? .onDevice)
}

/// 入力 `quizGenerationInput` とモデル `quizGenerationModel` の組み合わせで問いを作れない理由を返す。作れる時は nil。
///
/// `isModelAvailable` はモデルが今使えるか (端末内のモデルと PCC はモデルが返す使えるか、OpenAI・Gemini・Claude は API キーを保存しているか)。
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
            return privateCloudComputeUnavailableReason(hasEntitlement: hasPrivateCloudComputeEntitlement())
        case .openAI, .gemini, .claudeHaiku, .claudeOpus:
            return "API キーが保存されていない"
        }
    }
    guard quizGenerationInput == .pageText || acceptsImages else {
        return imagesNotAcceptedReason
    }
    return nil
}

/// PCC を使うために Apple が付ける entitlement の名前 ( https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.private-cloud-compute )
nonisolated let privateCloudComputeEntitlementName = "com.apple.developer.private-cloud-compute"

/// このビルドに、PCC を使う entitlement が付いているかを返す。
///
/// `PrivateCloudComputeLanguageModel` の `isAvailable` は entitlement が無くても true を返し、問いを作る時に失敗するため
/// (品質チェックのアプリで実測。`documents/quality-check-macos.md`)、別に確かめる。
/// macOS は動いているアプリの署名から読む。iOS は自分の署名の entitlement を読む公開の API が無いため、`Doquiz/Doquiz.entitlements` に書いたかを固定値で持つ
/// (ファイルと合っていることは `QuizGenerationTests` が確かめる)。
nonisolated func hasPrivateCloudComputeEntitlement() -> Bool {
    #if os(macOS)
        return SecTaskCreateFromSelf(nil).flatMap { SecTaskCopyValueForEntitlement($0, privateCloudComputeEntitlementName as CFString, nil) } as? Bool == true
    #else
        // Doquiz/Doquiz.entitlements に entitlement をまだ書いていないため (App ID の capability を先に有効にする。 https://github.com/bannzai/doquiz/issues/195 )
        return false
    #endif
}

/// PCC が使えない理由を返す。`hasEntitlement` はこのビルドに PCC を使う entitlement が付いているか。
nonisolated func privateCloudComputeUnavailableReason(hasEntitlement: Bool) -> String {
    hasEntitlement ? "PCC が使えない" : "PCC を使う許可 (entitlement) がこのビルドに付いていない"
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
