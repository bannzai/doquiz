#if DEBUG
    import Foundation
    import FoundationModels

    /// 受け取った今回の読書のページごとに、そのページの本文の最初の行を根拠の引用にした記述の問いを 1 問ずつ作る、偽の `QuizEngine`。
    ///
    /// 入力を読まない `FixedQuizEngine` では、問いの段が抽出した本文を受け取ったかを確かめられないため、受け取った本文から問いを作る。
    /// 録画から問いまでを通しで動かすテスト (`SampleReadingPipelineTests`) と、品質チェックの macOS アプリ (`DoquizQualityCheck`) を
    /// 本物のモデルを使わずに動かす時 (CI) に使う。
    struct PageQuotingQuizEngine: QuizEngine {
        /// 端末内のモデルが使えるか。問いの段まで進めるため、使えることにする。
        let availability = SystemLanguageModel.Availability.available

        /// `currentReadingPageTexts` のページごとに、本文の最初の行を根拠の引用にした問いを返す。ほかの引数は読まない。
        func makeQuestions(currentReadingPageTexts: [String], previousReadingPageTexts: [String], questionKinds: [QuestionKind], questionGuidance: String?) async throws -> [Question] {
            currentReadingPageTexts.map { pageText in
                Question(
                    id: UUID(),
                    createdDateTime: .now,
                    kind: .written,
                    text: "この場面で起きたことを書いてください",
                    choices: [],
                    modelAnswer: pageText,
                    evidenceQuote: String(pageText.split(separator: "\n").first ?? ""),
                    readingSession: nil
                )
            }
        }

        /// どの答えにも合っていると返す (判定は、この偽物を使う確かめの対象外のため)。
        func judgeWithModel(question: Question, answerText: String) async throws -> Bool {
            true
        }
    }
#endif
