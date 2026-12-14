import Foundation
import Testing

@testable import Doquiz

/// 品質チェックのコマンドの引数の読み取り (`qualityCheckOptions`)、API キーの読み取り (`qualityCheckAPIKeys`)、
/// 動かす組み合わせの並び (`qualityCheckCombinations`) を確かめる。
struct QualityCheckOptionsTests {
    /// 引数が無い時は、既定の録画と出力のディレクトリ、本物のモデル、全部のモデルを PCC を最後にした順で使うことを確かめる。
    @Test func 引数が無い時は既定の値を使う() throws {
        let options = try qualityCheckOptions(arguments: [])
        #expect(options.recordingsDirectoryURL == URL(filePath: "DoquizTests/SampleReadingRecordings"))
        #expect(options.outputDirectoryURL == URL(filePath: "tmp/quality-check"))
        #expect(!options.usesFakeModel)
        #expect(options.quizGenerationModels == [.onDevice, .openAI, .gemini, .claudeHaiku, .claudeOpus, .privateCloudCompute])
        #expect(options.graderModel == .openAI)
        #expect(options.commitHash == nil)
        #expect(options.questionKinds == [.comprehension, .summaryTrueFalse, .fillInTheBlank, .written])
        #expect(options.quizGenerationInputs == [.pageText, .pageImage])
        #expect(options.questionPromptCandidates == [releasedQuestionPromptCandidate])
        #expect(options.judgementPromptCandidates == [releasedJudgementPromptCandidate])
        #expect(options.runsRecordings)
        #expect(options.runsJudgementSamples)
        #expect(options.judgementRepetitions == qualityCheckDefaultJudgementRepetitions)
    }

    /// 指示の文の候補・入力・判定の回数・動かす部分の引数を読む。
    @Test func 候補と判定の引数を読む() throws {
        let options = try qualityCheckOptions(arguments: [
            "--inputs", "pageText", "--question-prompt-candidates", "singleQuestion,original", "--judgement-prompt-candidates",
            "pointsBeforeVerdictWithoutQuestionText,original", "--judgement-repetitions", "7", "--skip-recordings",
        ])
        #expect(options.quizGenerationInputs == [.pageText])
        #expect(options.questionPromptCandidates == [.singleQuestion, .original])
        #expect(options.judgementPromptCandidates == [.pointsBeforeVerdictWithoutQuestionText, .original])
        #expect(options.judgementRepetitions == 7)
        #expect(!options.runsRecordings)
        #expect(options.runsJudgementSamples)
        #expect(try !qualityCheckOptions(arguments: ["--skip-judgement-samples"]).runsJudgementSamples)
    }

    /// 録画と判定の見本の両方を飛ばす指定は読めない (何も動かさず報告も書かないまま成功で終わらないため。PR https://github.com/bannzai/doquiz/pull/184 のレビューで指摘された)。
    @Test func 録画と判定の見本の両方は飛ばせない() {
        #expect(throws: QualityCheckArgumentError.self) {
            try qualityCheckOptions(arguments: ["--skip-recordings", "--skip-judgement-samples"])
        }
    }

    /// 知らない候補の名前と、1 より小さい判定の回数は読めない。
    @Test(arguments: [
        ["--question-prompt-candidates", "Original"],
        ["--judgement-prompt-candidates", "original,unknown"],
        ["--judgement-repetitions", "0"],
        ["--judgement-repetitions", "abc"],
        ["--inputs", "image"],
    ])
    func 知らない候補と1より小さい回数は読めない(arguments: [String]) {
        #expect(throws: QualityCheckArgumentError.self) {
            try qualityCheckOptions(arguments: arguments)
        }
    }

    /// 本物のモデルの時は、モデルごと・問いを作る指示の文の候補ごと・入力ごとに組み合わせを返す。
    @Test func 候補ごとの組み合わせを返す() throws {
        #expect(
            qualityCheckCombinations(
                options: try qualityCheckOptions(arguments: ["--models", "onDevice", "--inputs", "pageText", "--question-prompt-candidates", "original,singleQuestion"]),
                apiKeys: [:]
            ).map { "\($0.quizGenerationModelName) × \($0.questionPromptCandidate.rawValue) × \($0.quizGenerationInput.rawValue)" } == [
                "onDevice × original × pageText", "onDevice × singleQuestion × pageText",
            ])
    }

    /// 全部の引数を読み、`--models` は書いた順のモデルにすることを確かめる。
    @Test func 全部の引数を読む() throws {
        let options = try qualityCheckOptions(arguments: [
            "--recordings", "/tmp/recordings", "--output", "/tmp/out", "--fake-model", "--models", "privateCloudCompute,onDevice", "--grader-model", "privateCloudCompute",
            "--commit", "abc1234", "--question-kinds", "written,summaryTrueFalse",
        ])
        #expect(options.recordingsDirectoryURL == URL(filePath: "/tmp/recordings"))
        #expect(options.outputDirectoryURL == URL(filePath: "/tmp/out"))
        #expect(options.usesFakeModel)
        #expect(options.quizGenerationModels == [.privateCloudCompute, .onDevice])
        #expect(options.graderModel == .privateCloudCompute)
        #expect(options.commitHash == "abc1234")
        #expect(options.questionKinds == [.written, .summaryTrueFalse])
    }

    /// 知らないモデルの名前は、似た名前 (大文字小文字の違い) でも読めない error にすることを確かめる。
    @Test func 知らないモデルの名前は読めない() {
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--models", "OnDevice"]) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--models", "onDevice,claude"]) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--grader-model", "claude"]) }
    }

    /// 知らない問いの種類の名前は、似た名前 (大文字小文字の違い・表示の名前) でも読めない error にし、種類が 1 つも無い値も error にすることを確かめる。
    @Test func 知らない問いの種類の名前は読めない() {
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--question-kinds", "SummaryTrueFalse"]) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--question-kinds", "written,要約の正誤"]) }
        // 種類が 1 つも無い値は、問いを 1 問も作らない実行になるため読めない
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--question-kinds", ""]) }
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--question-kinds", ","]) }
    }

    /// 値を取る引数が最後にあって値が無い時は、読めない error にすることを確かめる (境界)。
    @Test func 値を取る引数に値が無い時は読めない() {
        for argument in ["--recordings", "--output", "--models", "--grader-model", "--commit", "--question-kinds"] {
            #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: [argument]) }
        }
    }

    /// 知らない引数は、似た綴り (`--fake-models`) でも読めない error にすることを確かめる。
    @Test func 知らない引数は読めない() {
        #expect(throws: QualityCheckArgumentError.self) { try qualityCheckOptions(arguments: ["--fake-models"]) }
    }

    /// API キーは `OPENAI_API_KEY`・`GEMINI_API_KEY`・`ANTHROPIC_API_KEY` から読み、空の値と無い値はキーが無いものとすることを確かめる。
    @Test func 決まった環境変数のAPIキーを読み空の値は無いものとする() {
        #expect(
            qualityCheckAPIKeys(environment: ["OPENAI_API_KEY": "openai-test", "GEMINI_API_KEY": "gemini-test", "ANTHROPIC_API_KEY": "anthropic-test"])
                == [.openAI: "openai-test", .gemini: "gemini-test", .anthropic: "anthropic-test"])
        #expect(qualityCheckAPIKeys(environment: ["OPENAI_API_KEY": "", "GEMINI_KEY": "gemini-test", "CLAUDE_API_KEY": "anthropic-test"]).isEmpty)
        #expect(qualityCheckAPIKeys(environment: ["ANTHROPIC_API_KEY": ""]).isEmpty)
    }

    /// 偽のモデルの時は、本文の文字列の入力と偽のモデルの組み合わせ 1 つだけを返し、それが使えることを確かめる。
    @Test func 偽のモデルの時は組み合わせを1つだけ返す() throws {
        let combinations = qualityCheckCombinations(options: try qualityCheckOptions(arguments: ["--fake-model"]), apiKeys: [:])
        #expect(combinations.map(\.quizGenerationInput) == [.pageText])
        #expect(combinations.map(\.quizGenerationModelName) == [qualityCheckFakeModelName])
        guard case .success = combinations[0].checkAvailabilityAndMakeQuizEngineMaker() else {
            Issue.record("偽のモデルの組み合わせが使えない")
            return
        }
    }

    /// 本物のモデルの時は、モデルごと (指定した順)・入力ごとの組み合わせを返すことを確かめる (使えるかは動かす直前まで聞かないため、ここでは呼ばない)。
    @Test func 本物のモデルの時はモデルごと入力ごとに返す() throws {
        #expect(
            qualityCheckCombinations(options: try qualityCheckOptions(arguments: ["--models", "gemini,onDevice"]), apiKeys: [:]).map { "\($0.quizGenerationModelName) × \($0.quizGenerationInput.rawValue)" } == [
                "gemini × pageText", "gemini × pageImage", "onDevice × pageText", "onDevice × pageImage",
            ])
    }

    /// 外部の LLM の API キーが無い時は、その組み合わせが「API キーが保存されていない」理由で使えないことを確かめる。
    @Test func 外部のLLMはAPIキーが無いと使えない() throws {
        guard
            case .failure(let unavailableError) = qualityCheckCombinations(options: try qualityCheckOptions(arguments: ["--models", "openAI"]), apiKeys: [:])[0]
                .checkAvailabilityAndMakeQuizEngineMaker()
        else {
            Issue.record("API キーが無いのに使えることになった")
            return
        }
        #expect(unavailableError.reason == "API キーが保存されていない")
    }

    /// Claude の 2 つのモデルは、Anthropic のキー 1 つでどちらも使え、キーが無い時と、別の提供元のキーだけがある時は使えない。
    @Test(arguments: [QuizGenerationModel.claudeHaiku, .claudeOpus])
    func claudeのモデルはAnthropicのキーで使える(quizGenerationModel: QuizGenerationModel) throws {
        let options = try qualityCheckOptions(arguments: ["--models", quizGenerationModel.rawValue, "--grader-model", quizGenerationModel.rawValue])
        #expect(options.graderModel == quizGenerationModel)
        guard case .success = qualityCheckCombinations(options: options, apiKeys: [.anthropic: "anthropic-test"])[0].checkAvailabilityAndMakeQuizEngineMaker() else {
            Issue.record("Anthropic のキーがあるのに使えないことになった")
            return
        }
        guard case .failure(let unavailableError) = qualityCheckCombinations(options: options, apiKeys: [.openAI: "openai-test"])[0].checkAvailabilityAndMakeQuizEngineMaker()
        else {
            Issue.record("Anthropic のキーが無いのに使えることになった")
            return
        }
        #expect(unavailableError.reason == "API キーが保存されていない")
    }

    /// 外部の LLM の API キーがある時は、本文の文字列の入力の組み合わせが使えることを確かめる (上のテストの反対側)。
    @Test func 外部のLLMはAPIキーがあれば本文の文字列の入力で使える() throws {
        let combinations = qualityCheckCombinations(options: try qualityCheckOptions(arguments: ["--models", "openAI"]), apiKeys: [.openAI: "sk-test"])
        #expect(combinations[0].quizGenerationInput == .pageText)
        guard case .success = combinations[0].checkAvailabilityAndMakeQuizEngineMaker() else {
            Issue.record("API キーがあるのに使えないことになった")
            return
        }
    }
}
