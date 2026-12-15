import Foundation

/// フィードバックのファイル (zip) の中の、問いの中身を書いた JSON のファイルの名前。
nonisolated let feedbackJSONFileName = "feedback.json"

/// フィードバックのファイル (zip) の中の、読書中に取り込んだ画面の動画のファイルの名前。読書の動画が無い時は入れない。
nonisolated let feedbackVideoFileName = "reading.mp4"

/// 実機でおかしな問いを見つけた時に、owner が共有シートで Mac へ送るフィードバックの中身。`feedbackJSONFileName` の JSON に書く。
///
/// 端末 (`makeFeedback`) が書き、Mac の品質チェックのアプリ (`DoquizQualityCheck` の `--feedback`) が読んで、同じ動画から問いを作り直した結果と並べる。
/// 端末と Mac の両方で読むため、SwiftData の `@Model` を持たず、JSON にできる値だけを持つ。
nonisolated struct Feedback: Codable, Equatable {
    /// フィードバックのボタンを押してファイルを作った日時。
    let createdDateTime: Date
    /// owner が書いたメモ (任意の 1 行)。書かなかった時は空。
    let memo: String
    /// アプリの版 (`CFBundleShortVersionString`)。
    let appVersion: String
    /// アプリのビルドの番号 (`CFBundleVersion`)。
    let buildNumber: String
    /// OS の版 (例: `iOS 27.1`)。
    let osVersion: String
    /// 問いを作るモデルへの指示の文の候補 (`QuestionPromptCandidate` の生の値)。ボタンを押した時に、このビルドが問いを作るのに使う候補。
    /// 問いは保存した時の候補を持たないため、前の版のビルドで作った問いを履歴から送った時は、問いを作った時の候補と違うことがある (`appVersion` と `buildNumber` も押した時の値のため、違うかどうかはこのファイルだけでは分からない)。
    let questionPromptCandidate: String
    /// 答えを判定するモデルへの指示の文の候補 (`JudgementPromptCandidate` の生の値)。`questionPromptCandidate` と同じく、ボタンを押した時の候補。
    let judgementPromptCandidate: String
    /// 読んだ本の名前。
    let bookTitle: String
    /// 本の出題の設定の、出題する問いの種類 (`QuestionKind` の生の値)。ボタンを押した時の設定で、Mac で問いを作り直す時に使う。
    /// 読書の記録は問いを作った時の設定を持たないため、設定を変えた後に履歴から送った時は、問いを作った時の設定と違うことがある (作った問いの種類は `FeedbackQuestion.kind` で分かる)。
    /// 生の値で持つのは、`QuestionKind` がアプリの main actor に属し、端末と Mac の両方で main actor の外から JSON に書き読みするこの型に置けないため
    /// (品質チェックの報告の `QualityCheckQuestion.kind` と同じ扱い)。
    let questionKinds: [String]
    /// 本の出題の設定の、問いの作り方の指示。無い時は nil。`questionKinds` と同じく、ボタンを押した時の設定。
    let questionGuidance: String?
    /// 読書を始めた日時。
    let readingStartedDateTime: Date
    /// 読書を終えた日時。終えていない時は nil。
    let readingEndedDateTime: Date?
    /// どの問いでボタンを押したか。`questions` の中の位置。履歴の読書の画面のように、問いを選ばずに押した時と、問いが無い時は nil。
    let pressedQuestionIndex: Int?
    /// 同じ本の、この読書より前の読書のページの本文。読んだ順で、前の読書が無い時は空。
    /// 問いを作るモデルへの入力に前の読書の本文も入るため、Mac で同じ入力から作り直せるよう入れる (`previousReadingPageTexts`)。
    let previousReadingPageTexts: [String]
    /// その読書で抽出した本文。取り込んだ順。
    let pages: [FeedbackPage]
    /// その読書の問いの全部。作った順。
    let questions: [FeedbackQuestion]
}

/// フィードバックの、その読書で抽出したページ 1 つ。値は `CapturedPage` の同じ名前の値。
nonisolated struct FeedbackPage: Codable, Equatable {
    /// 取り込んだ日時。
    let capturedDateTime: Date
    /// 抽出した本文。
    let text: String
}

/// フィードバックの、その読書の問い 1 つ。値は `Question` の同じ名前の値。
nonisolated struct FeedbackQuestion: Codable, Equatable {
    /// 問いの種類 (`QuestionKind` の生の値。生の値で持つ理由は `Feedback.questionKinds`)。
    let kind: String
    /// 問いの文。
    let text: String
    /// 選択肢。
    let choices: [String]
    /// 模範の答え。
    let modelAnswer: String
    /// 根拠の引用。
    let evidenceQuote: String
    /// 利用者の答えと判定。答えた順。
    let answers: [FeedbackAnswer]
}

/// フィードバックの、利用者の答え 1 つ。値は `Answer` の同じ名前の値。
nonisolated struct FeedbackAnswer: Codable, Equatable {
    /// 答えた日時。
    let answeredDateTime: Date
    /// 利用者の答え。
    let text: String
    /// 合っていると判定したか。
    let isCorrect: Bool
}

/// フィードバックのファイルと、Mac の作り直しの報告の JSON を書く encoder を作る。同じ中身なら同じ JSON になるよう、キーを並べて書く。
nonisolated func makeFeedbackJSONEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .iso8601
    return encoder
}

/// `feedback` を、フィードバックのファイルに書く JSON にして返す。同じ中身なら同じ JSON になる (キーを並べて書く)。
nonisolated func feedbackJSON(feedback: Feedback) throws -> Data {
    try makeFeedbackJSONEncoder().encode(feedback)
}

/// フィードバックのファイルの JSON `data` を読んで返す。読めない時は error を投げる。
nonisolated func decodeFeedback(data: Data) throws -> Feedback {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(Feedback.self, from: data)
}
