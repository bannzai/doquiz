import CoreGraphics
import Foundation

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
/// 生の値は、開発者メニューで選んだモデルの保存 (`developerMenuQuizGenerationModelKey`) と、API キーの Keychain の account に書くため、変えない。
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
    }
}

/// クイズの画面に出す、問いを作った入力とモデルの組み合わせの文を返す (例: 「本文の文字列 × 端末内のモデル」)。
func quizGenerationLabel(quizGenerationInput: QuizGenerationInput, quizGenerationModel: QuizGenerationModel) -> String {
    quizGenerationInputLabel(quizGenerationInput: quizGenerationInput) + " × "
        + quizGenerationModelLabel(quizGenerationModel: quizGenerationModel)
}

/// `quizGenerationModel` のモデルを使うのに、開発者メニューで保存する API キーが要るかを返す。
func usesAPIKey(quizGenerationModel: QuizGenerationModel) -> Bool {
    switch quizGenerationModel {
    case .onDevice, .privateCloudCompute:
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

/// 問いを作る時に使う入力とモデルを返す。
///
/// `storedInput` と `storedModel` は開発者メニューで選んで保存した値 (選んでいない時は nil)。
/// `hasDeveloperMenu` が false の時 (配るビルド) は、保存した値を見ずに、本文の文字列と端末内のモデルを返す
/// (開発者メニューのあるビルドで外部のモデルを選んだ端末に、配るビルドを上書きで入れた時に、本文を端末の外に出さないため。
/// `documents/adr/0002-on-device-only-infrastructure.md`)。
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
/// `isModelAvailable` はモデルが今使えるか (端末内のモデルと PCC はモデルが返す使えるか、OpenAI と Gemini は API キーを保存しているか)。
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
            return "PCC が使えない"
        case .openAI, .gemini:
            return "API キーが保存されていない"
        }
    }
    guard quizGenerationInput == .pageText || acceptsImages else {
        return imagesNotAcceptedReason
    }
    return nil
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
