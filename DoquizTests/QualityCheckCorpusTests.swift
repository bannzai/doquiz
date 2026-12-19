import DoquizClaude
import Foundation
import Testing

@testable import Doquiz

/// 品質チェックで本文から大量に問いを作る仕組み (`QualityCheckCorpus.swift` の読書の区切り方・問いごとの結果・数の表) と、
/// その引数 (`--corpus`・`--corpus-reading-limit`・`--corpus-model`・`--corpus-character-limit`) の読み取りを確かめる。
struct QualityCheckCorpusTests {
    /// `count` 文字の段落 (`character` を並べたもの) を返す。
    private func paragraph(character: Character, count: Int) -> String {
        String(repeating: character, count: count)
    }

    /// 本文は段落の切れ目で、8000・4000・1600 文字の順に繰り返す上限を超えない所まで 1 回の読書にすることを確かめる (上限ちょうどは同じ読書に入れる境界)。
    @Test func 本文を段落の切れ目で決まった文字数ごとに区切る() {
        // 1 回目: 3999 + 改行 + 4000 = 8000 文字 (上限ちょうど)。2 回目: 4000 文字。3 回目: 1600 文字。4 回目: 上限 8000 に戻る
        #expect(
            qualityCheckCorpusReadingTexts(
                text: [
                    paragraph(character: "あ", count: 3999), paragraph(character: "い", count: 4000), paragraph(character: "う", count: 4000),
                    paragraph(character: "え", count: 1600), paragraph(character: "お", count: 1), paragraph(character: "か", count: 5000),
                ]
                .joined(separator: "\n")
            ).map(\.count) == [8000, 4000, 1600, 5000 + 1 + 1]
        )
    }

    /// 上限を 1 文字でも超える段落は次の読書に回し、1 段落だけで上限を超える時はその段落を 1 回の読書にすることを確かめる (上限 + 1 の境界)。
    @Test func 上限を超える段落は次の読書に回し1段落だけで超える時はそのまま使う() {
        #expect(
            qualityCheckCorpusReadingTexts(
                text: [paragraph(character: "あ", count: 4000), paragraph(character: "い", count: 4000), paragraph(character: "う", count: 9000)]
                    .joined(separator: "\n")
            ).map(\.count) == [4000, 4000, 9000]
        )
    }

    /// 空の本文と空の段落だけの本文は、読書を作らないことを確かめる。
    @Test func 空の本文は読書を作らない() {
        #expect(qualityCheckCorpusReadingTexts(text: "").isEmpty)
        #expect(qualityCheckCorpusReadingTexts(text: "\n \n\n").isEmpty)
        #expect(qualityCheckCorpusReadingTexts(text: "\n本文\n\n").first == "本文")
    }

    /// 読書は、各本文の 1 回目を一覧の順に並べてから 2 回目を並べ、ID・前の読書の本文・ずらした問いの種類を付けることを確かめる。
    @Test func 読書を本文の回ごとに並べて前の読書と問いの種類を付ける() throws {
        let texts = [
            "a": [paragraph(character: "あ", count: 8000), paragraph(character: "い", count: 10)].joined(separator: "\n"),
            "b": paragraph(character: "う", count: 100),
        ]
        let readings = qualityCheckCorpusReadings(
            sources: [QualityCheckCorpusSource(id: "a"), QualityCheckCorpusSource(id: "b")],
            text: { texts[$0]! },
            questionKinds: [.comprehension, .summaryTrueFalse, .fillInTheBlank]
        )
        #expect(readings.map(\.id) == ["a#0", "b#0", "a#1"])
        #expect(readings.map(\.previousText) == ["", "", paragraph(character: "あ", count: 8000)])
        #expect(readings[2].text == paragraph(character: "い", count: 10))
        #expect(
            readings.map(\.questionKinds) == [
                [.comprehension, .summaryTrueFalse, .fillInTheBlank],
                [.summaryTrueFalse, .fillInTheBlank, .comprehension],
                [.fillInTheBlank, .comprehension, .summaryTrueFalse],
            ]
        )
    }

    /// 本文を読めない時は、そのエラーを投げることを確かめる (読めない本文を飛ばして少ない数で報告しないため)。
    @Test func 本文を読めない時はエラーを投げる() {
        /// 本文を読めなかったことを表す、テストのためのエラー。
        struct ReadError: Error {}
        #expect(throws: ReadError.self) {
            try qualityCheckCorpusReadings(sources: [QualityCheckCorpusSource(id: "a")], text: { _ in throw ReadError() }, questionKinds: [.written])
        }
    }

    /// 問いごとの結果を、`planQuestions` が決めた種類と本文と組にし、通った・捨てた・失敗したの別と中身を記録することを確かめる。
    @Test func 問いごとの結果を計画した問いと組にする() async {
        let reading = QualityCheckCorpusReading(
            id: "a#1",
            text: paragraph(character: "あ", count: 1600) + "\n" + paragraph(character: "い", count: 799),
            previousText: "前の本文",
            questionKinds: [.written, .comprehension]
        )
        let question = Question(
            id: UUID(), createdDateTime: .now, kind: .written, text: "問い", choices: ["甲", "乙"], modelAnswer: "答え", evidenceQuote: "引用", readingSession: nil
        )
        /// 問いを作れなかったことを表す、テストのためのエラー。
        struct GenerationError: Error {}
        let attempts = await qualityCheckCorpusAttempts(reading: reading, questionPromptCandidate: .original, characterLimit: 2048) { recordQuestionAttempt in
            recordQuestionAttempt(.accepted(question), QualityCheckTokenUsage(inputTokenCount: 1200, outputTokenCount: 300))
            recordQuestionAttempt(.rejected(question, .summaryIsInterrogative), nil)
            recordQuestionAttempt(.failed(GenerationError()), QualityCheckTokenUsage(inputTokenCount: 0, outputTokenCount: 0))
        }
        // 2400 文字は 800 文字ごとに 1 問で 3 問。種類は渡した順に繰り返す
        let questionPlans = planQuestions(
            currentReadingPageTexts: [reading.text], previousReadingPageTexts: [reading.previousText], questionKinds: reading.questionKinds, characterLimit: 2048
        )
        #expect(attempts.map(\.questionKind) == [.written, .comprehension, .written])
        #expect(attempts.map(\.status) == [.accepted, .rejected, .failed])
        #expect(attempts.map(\.questionPlanIndex) == [0, 1, 2])
        #expect(attempts.map(\.readingID) == ["a#1", "a#1", "a#1"])
        #expect(attempts.allSatisfy { $0.questionPromptCandidate == .original })
        #expect(attempts.map(\.currentReadingText) == questionPlans.map(\.currentReadingText))
        #expect(attempts.map(\.previousReadingText) == questionPlans.map(\.previousReadingText))
        #expect(attempts[0].questionText == "問い")
        #expect(attempts[0].choices == ["甲", "乙"])
        #expect(attempts[0].modelAnswer == "答え")
        #expect(attempts[0].evidenceQuote == "引用")
        #expect(attempts[0].rejectionReason == nil)
        #expect(attempts[1].rejectionReason == .summaryIsInterrogative)
        #expect(attempts[2].questionText == nil)
        #expect(attempts[2].errorDescription != nil)
        #expect(attempts.allSatisfy { $0.seconds >= 0 })
        // トークンの数は問いごとに受け取った値を書き、受け取らなかった問いは nil にする (0 は 0 のまま書く境界)
        #expect(attempts.map(\.inputTokenCount) == [1200, nil, 0])
        #expect(attempts.map(\.outputTokenCount) == [300, nil, 0])
    }

    /// 結果が計画した問いより少ない時 (途中で止まった時) は、受け取った分だけを返すことを確かめる。
    @Test func 結果が計画より少ない時は受け取った分だけ返す() async {
        let reading = QualityCheckCorpusReading(id: "a#0", text: paragraph(character: "あ", count: 2400), previousText: "", questionKinds: [.written])
        let question = Question(
            id: UUID(), createdDateTime: .now, kind: .written, text: "問い", choices: [], modelAnswer: "答え", evidenceQuote: "引用", readingSession: nil
        )
        #expect(
            await qualityCheckCorpusAttempts(reading: reading, questionPromptCandidate: .original, characterLimit: 2048) { recordQuestionAttempt in
                recordQuestionAttempt(.accepted(question), nil)
            }.count == 1
        )
        #expect(await qualityCheckCorpusAttempts(reading: reading, questionPromptCandidate: .original, characterLimit: 2048) { _ in }.isEmpty)
    }

    /// 偽のモデルは、計画した問い 1 問ごとに、失敗せずに問いを返すことを確かめる (CI で本文から報告までの仕組みを通すため)。
    @Test func 偽のモデルは計画した問いごとに問いを返す() async {
        let reading = QualityCheckCorpusReading(
            id: "a#0", text: paragraph(character: "あ", count: 1000) + "\n" + paragraph(character: "い", count: 1000), previousText: "", questionKinds: [.written, .comprehension]
        )
        let attempts = await qualityCheckCorpusAttempts(reading: reading, questionPromptCandidate: .original, characterLimit: qualityCheckCorpusFakeCharacterLimit) {
            recordQuestionAttempt in
            await makeQualityCheckCorpusFakeQuestions(reading: reading, characterLimit: qualityCheckCorpusFakeCharacterLimit) { recordQuestionAttempt($0, nil) }
        }
        #expect(attempts.count == 3)
        #expect(attempts.allSatisfy { $0.status != .failed && $0.questionText != nil })
    }

    /// 数の表は、候補ごとに、種類ごとの予定・モデルが返した・捨てた・利用者に出る・失敗の数と、捨てた理由の数を書くことを確かめる。
    @Test func 数の表を候補ごと種類ごとに書く() {
        /// 読書 `readingID`・候補 `candidate`・種類 `kind`・結果 `status`・捨てた理由 `reason` の、2 秒かかった結果を返す。
        func attempt(readingID: String, candidate: QuestionPromptCandidate, kind: QuestionKind, status: QualityCheckCorpusAttemptStatus, reason: QuestionRejectionReason? = nil) -> QualityCheckCorpusAttempt {
            QualityCheckCorpusAttempt(
                readingID: readingID, questionPromptCandidate: candidate, questionPlanIndex: 0, questionKind: kind, status: status,
                questionText: status == .failed ? nil : "問い", choices: nil, modelAnswer: nil, evidenceQuote: nil, rejectionReason: reason,
                errorDescription: status == .failed ? "失敗" : nil, currentReadingText: "本文", previousReadingText: "", seconds: 2
            )
        }
        #expect(
            qualityCheckCorpusReportText(attempts: [
                attempt(readingID: "a#0", candidate: .singleQuestion, kind: .comprehension, status: .accepted),
                attempt(readingID: "a#0", candidate: .singleQuestion, kind: .summaryTrueFalse, status: .rejected, reason: .summaryIsInterrogative),
                attempt(readingID: "b#0", candidate: .singleQuestion, kind: .written, status: .failed),
                attempt(readingID: "a#0", candidate: .original, kind: .written, status: .accepted),
            ]) == """
                ## 指示の文の候補: singleQuestion

                読書: 2 回 / 問い 1 問の平均: 2 秒

                | 問いの種類 | 予定した問い | モデルが返した問い | 検査で捨てた問い | 利用者に出る問い | 失敗 |
                | --- | ---: | ---: | ---: | ---: | ---: |
                | comprehension | 1 | 1 | 0 | 1 | 0 |
                | summaryTrueFalse | 1 | 1 | 1 | 0 | 0 |
                | fillInTheBlank | 0 | 0 | 0 | 0 | 0 |
                | written | 1 | 0 | 0 | 0 | 1 |
                | 全部 | 3 | 2 | 1 | 1 | 1 |

                検査で捨てた理由: summaryIsInterrogative 1

                ## 指示の文の候補: original

                読書: 1 回 / 問い 1 問の平均: 2 秒

                | 問いの種類 | 予定した問い | モデルが返した問い | 検査で捨てた問い | 利用者に出る問い | 失敗 |
                | --- | ---: | ---: | ---: | ---: | ---: |
                | comprehension | 0 | 0 | 0 | 0 | 0 |
                | summaryTrueFalse | 0 | 0 | 0 | 0 | 0 |
                | fillInTheBlank | 0 | 0 | 0 | 0 | 0 |
                | written | 1 | 1 | 0 | 1 | 0 |
                | 全部 | 1 | 1 | 0 | 1 | 0 |

                検査で捨てた理由: 0

                """
        )
        #expect(qualityCheckCorpusReportText(attempts: []) == "\n")
    }

    /// 問いごとの結果は JSON の 1 行に書いて読み戻せることを確かめる (止まった実行を続ける時に読み戻すため)。
    @Test func 問いごとの結果をJSONで書いて読み戻せる() throws {
        let attempt = QualityCheckCorpusAttempt(
            readingID: "a#0", questionPromptCandidate: .original, questionPlanIndex: 2, questionKind: .fillInTheBlank, status: .rejected,
            questionText: "問い", choices: [], modelAnswer: "答え", evidenceQuote: "引用", rejectionReason: .summaryIsInterrogative,
            errorDescription: nil, currentReadingText: "本文\n2 行目", previousReadingText: "", seconds: 1.5, inputTokenCount: 10, outputTokenCount: 20
        )
        let attemptJSONData = try JSONEncoder().encode(attempt)
        #expect(!attemptJSONData.contains(UInt8(ascii: "\n")))
        #expect(try JSONDecoder().decode(QualityCheckCorpusAttempt.self, from: attemptJSONData) == attempt)
    }

    /// トークンの数と本文の文字数の上限を記録する前の結果 (キーの無い JSON) も読み戻せ、その値は nil になることを確かめる
    /// (前の版で書いた `corpus-attempts.jsonl`・`corpus-conditions.json` を読むため)。
    @Test func トークンの数と文字数の上限の無い前の結果も読み戻せる() throws {
        let attempt = try JSONDecoder().decode(
            QualityCheckCorpusAttempt.self,
            from: Data(
                #"{"currentReadingText":"本文","previousReadingText":"","questionKind":"written","questionPlanIndex":0,"questionPromptCandidate":"original","readingID":"a#0","seconds":1,"status":"accepted"}"#.utf8
            )
        )
        #expect(attempt.inputTokenCount == nil)
        #expect(attempt.outputTokenCount == nil)
        let conditions = try JSONDecoder().decode(
            QualityCheckCorpusConditions.self, from: Data(#"{"quizGenerationModel":"onDevice","questionKinds":["written"]}"#.utf8)
        )
        #expect(conditions.characterLimit == nil)
        #expect(conditions != QualityCheckCorpusConditions(quizGenerationModel: "onDevice", commitHash: nil, questionKinds: [.written], characterLimit: 2048))
    }

    /// `--corpus` と `--corpus-reading-limit` を読み、`--corpus` の時は録画と判定の見本を飛ばす指定が無くても読めることを確かめる。
    @Test func 本文の引数を読む() throws {
        let options = try qualityCheckOptions(arguments: ["--corpus", "QualityCheckCorpus", "--corpus-reading-limit", "3", "--fake-model", "--question-prompt-candidates", "original"])
        #expect(options.corpusDirectoryURL == URL(filePath: "QualityCheckCorpus"))
        #expect(options.corpusReadingLimit == 3)
        #expect(options.questionPromptCandidates == [.original])
        #expect(try qualityCheckOptions(arguments: []).corpusDirectoryURL == nil)
        #expect(try qualityCheckOptions(arguments: ["--corpus", "c"]).corpusReadingLimit == nil)
    }

    /// `--corpus` は、外部の LLM を呼ぶ引数 (モデル・採点・入力・録画・判定の見本) と、フィードバックの動画 (`--feedback`。指定しても本文から作る方だけが動き、黙って無視されるため) と同時に指定できないことを確かめる。
    @Test(arguments: [
        ["--models", "onDevice"], ["--grader-model", "openAI"], ["--inputs", "pageText"], ["--recordings", "r"], ["--skip-recordings"],
        ["--skip-judgement-samples"], ["--judgement-prompt-candidates", "original"], ["--judgement-repetitions", "2"], ["--feedback", "f"],
    ])
    func 本文の時は外部のLLMを呼ぶ引数を指定できない(arguments: [String]) {
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus", "c"] + arguments) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: arguments + ["--corpus", "c"]) }
    }

    /// 読書の数の上限は 1 以上の数で、`--corpus` が無い時は指定できないことを確かめる (0 と数でない値は境界と異常)。
    @Test func 読書の数の上限は1以上でcorpusと一緒に指定する() throws {
        #expect(try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-reading-limit", "1"]).corpusReadingLimit == 1)
        for value in ["0", "-1", "abc"] {
            #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-reading-limit", value]) }
        }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus-reading-limit", "1"]) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus"]) }
    }

    /// 本文から問いを作るモデルは既定が端末内のモデルで、6 つのモデルのどれも選べ、`--corpus` が無い時は指定できないことを確かめる
    /// (6 つのモデルで同じ本文から問いを作って比べるため。知らない名前は異常)。
    @Test func 本文から問いを作るモデルは6つのどれかでcorpusと一緒に指定する() throws {
        #expect(try qualityCheckOptions(arguments: ["--corpus", "c"]).corpusQuizGenerationModel == .onDevice)
        #expect(try qualityCheckOptions(arguments: ["--corpus-model", "onDevice", "--corpus", "c"]).corpusQuizGenerationModel == .onDevice)
        for quizGenerationModel in QuizGenerationModel.allCases {
            #expect(try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-model", quizGenerationModel.rawValue]).corpusQuizGenerationModel == quizGenerationModel)
        }
        for value in ["pcc", "claude", ""] {
            #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-model", value]) }
        }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus-model", "privateCloudCompute"]) }
    }

    /// 1 回に渡す本文の文字数の上限は、既定が nil (端末内のモデルの量から決める) で、1 以上の数を読み、`--corpus` が無い時は指定できないことを確かめる
    /// (0・負の数・数でない値は境界と異常)。
    @Test func 本文の文字数の上限は1以上でcorpusと一緒に指定する() throws {
        #expect(try qualityCheckOptions(arguments: ["--corpus", "c"]).corpusCharacterLimit == nil)
        #expect(try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-character-limit", "1"]).corpusCharacterLimit == 1)
        #expect(try qualityCheckOptions(arguments: ["--corpus-character-limit", "2048", "--corpus", "c"]).corpusCharacterLimit == 2048)
        for value in ["0", "-1", "abc"] {
            #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus", "c", "--corpus-character-limit", value]) }
        }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--corpus-character-limit", "2048"]) }
    }

    /// Claude のアクセストークンは `ANTHROPIC_AUTH_TOKEN` から読み、空の値と無い値はトークンが無いものとすることを確かめる。
    @Test func アクセストークンは決まった環境変数から読み空の値は無いものとする() {
        #expect(qualityCheckClaudeAuthToken(environment: ["ANTHROPIC_AUTH_TOKEN": "token"]) == "token")
        #expect(qualityCheckClaudeAuthToken(environment: ["ANTHROPIC_AUTH_TOKEN": ""]) == nil)
        #expect(qualityCheckClaudeAuthToken(environment: ["ANTHROPIC_API_KEY": "key"]) == nil)
    }

    #if compiler(>=6.4)
        /// Claude の 2 つのモデルの時だけ、それぞれのモデルの名前の Claude のモデルを返し、ほかのモデルの時は nil を返すことを確かめる
        /// (Haiku と Opus を取り違えると、比べた表の 2 つのモデルの値が入れ替わるため)。
        @Test func 二つのClaudeのモデルだけアクセストークンで呼ぶモデルを返す() {
            for quizGenerationModel in QuizGenerationModel.allCases {
                #expect(
                    (qualityCheckClaudeLanguageModel(quizGenerationModel: quizGenerationModel, authToken: "token") as? ClaudeLanguageModel)?.model.id
                        == [QuizGenerationModel.claudeHaiku: "claude-haiku-5-5", .claudeOpus: "claude-opus-5-5"][quizGenerationModel]
                )
            }
        }
    #endif
}
