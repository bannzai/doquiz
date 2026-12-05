#if DEBUG
    import CoreGraphics
    import Foundation
    import FoundationModels

    /// 品質チェックのコマンドの引数を読んだ値。
    nonisolated struct QualityCheckOptions: Equatable {
        /// 見本の録画 (`sampleReadingRecordingFileName` の名前のファイル) を置いたディレクトリ。
        var recordingsDirectoryURL = URL(filePath: "DoquizTests/SampleReadingRecordings")
        /// 報告 (`report.json`・`report.txt`) を書き出すディレクトリ。
        var outputDirectoryURL = URL(filePath: "tmp/quality-check")
        /// true の時は本物のモデルを使わず、偽のモデル (`PageQuotingQuizEngine`) で本文の文字列の入力だけを動かす (CI で使う)。
        var usesFakeModel = false
        /// 動かすモデル。既定は全部。PCC を最後にするのは、PCC が使えない環境で失敗しても、ほかのモデルの結果を先に報告に残すため。
        var quizGenerationModels: [QuizGenerationModel] = [.onDevice, .openAI, .gemini, .privateCloudCompute]
        /// 作った問いを採点するモデル (`gradeQuestion`)。偽のモデルの時は採点しない。
        ///
        /// 既定を OpenAI にしたのは、2026-12-02 の実測で、agent が読んで付けた良し悪しとの一致が最も多かったため
        /// (OpenAI 30 問中 29 問・Gemini 29 問中 25 問・端末内のモデル 23 問中 14 問。`documents/quality-check-macos.md` の「採点役のモデル」)。
        var graderModel = QuizGenerationModel.openAI
        /// 報告に書く commit。
        var commitHash: String?
        /// 出題する問いの種類。既定は全部 (問いの種類ごとの出来を同じ録画で比べるため)。
        /// このアプリのために書いた本 (misaki) の録画は本文が短く、問いが 1 問 (先頭の種類) だけになるため、その録画でほかの種類を確かめる時は 1 つに絞って動かす (青空文庫の本の録画では 3〜4 問作られる)。
        var questionKinds: [QuestionKind] = QuestionKind.allCases
    }

    /// `arguments` (コマンドの引数。実行ファイルの名前を除く) を読んで返す。読めない引数がある時は、その説明を投げる。
    ///
    /// - `--recordings <ディレクトリ>`: 見本の録画のディレクトリ (既定はリポジトリの根から動かす時の `DoquizTests/SampleReadingRecordings`)
    /// - `--output <ディレクトリ>`: 報告を書き出すディレクトリ (既定は git 管理外の `tmp/quality-check`)
    /// - `--fake-model`: 偽のモデルで動かす
    /// - `--models <名前,…>`: 動かすモデルを `QuizGenerationModel` の生の値で絞る (例: `onDevice,privateCloudCompute`)
    /// - `--grader-model <名前>`: 作った問いを採点するモデルを `QuizGenerationModel` の生の値で選ぶ (既定は `openAI`)
    /// - `--commit <hash>`: 報告に書く commit
    /// - `--question-kinds <名前,…>`: 出題する問いの種類を `QuestionKind` の生の値で、書いた順に選ぶ (例: `summaryTrueFalse`)
    func qualityCheckOptions(arguments: [String]) throws -> QualityCheckOptions {
        var options = QualityCheckOptions()
        var restArguments = arguments[...]
        while let argument = restArguments.popFirst() {
            switch argument {
            case "--fake-model":
                options.usesFakeModel = true
            case "--recordings", "--output", "--models", "--grader-model", "--commit", "--question-kinds":
                guard let value = restArguments.popFirst() else {
                    throw QualityCheckArgumentError(description: "\(argument) の値がありません")
                }
                switch argument {
                case "--recordings":
                    options.recordingsDirectoryURL = URL(filePath: value)
                case "--output":
                    options.outputDirectoryURL = URL(filePath: value)
                case "--models":
                    options.quizGenerationModels = try value.split(separator: ",").map { name in
                        guard let quizGenerationModel = QuizGenerationModel(rawValue: String(name)) else {
                            throw QualityCheckArgumentError(description: "知らないモデルです: \(name)")
                        }
                        return quizGenerationModel
                    }
                case "--grader-model":
                    guard let graderModel = QuizGenerationModel(rawValue: value) else {
                        throw QualityCheckArgumentError(description: "知らないモデルです: \(value)")
                    }
                    options.graderModel = graderModel
                case "--question-kinds":
                    options.questionKinds = try value.split(separator: ",").map { name in
                        guard let questionKind = QuestionKind(rawValue: String(name)) else {
                            throw QualityCheckArgumentError(description: "知らない問いの種類です: \(name)")
                        }
                        return questionKind
                    }
                    guard !options.questionKinds.isEmpty else {
                        throw QualityCheckArgumentError(description: "問いの種類が 1 つもありません")
                    }
                default:
                    options.commitHash = value
                }
            default:
                throw QualityCheckArgumentError(description: "知らない引数です: \(argument)")
            }
        }
        return options
    }

    /// コマンドの引数を読めなかったことを表す error。
    nonisolated struct QualityCheckArgumentError: Error, CustomStringConvertible {
        /// 読めなかった理由。
        let description: String
    }

    /// 品質チェックで動かす問いの作り方 1 つ。
    struct QualityCheckCombination {
        /// 問いを作る時の入力。
        let quizGenerationInput: QuizGenerationInput
        /// 報告に書くモデルの名前 (`QuizGenerationModel` の生の値か、偽のモデルの時は `qualityCheckFakeModelName`)。
        let quizGenerationModelName: String
        /// この組み合わせが使えるかを確かめ、使える時は生成器の作り方 (足したページの画像と、問い 1 問ごとの結果を受け取る処理を受け取って生成器を返す) を、使えない時は理由を返す。
        ///
        /// 組み合わせを動かす直前に呼ぶ (モデルが使えるかを聞くだけで PCC のモデルを作るため、PCC を聞くのを PCC の番まで遅らせ、
        /// それより前の組み合わせの報告を先に書き出す)。
        let checkAvailabilityAndMakeQuizEngineMaker: () -> Result<([CGImage], @escaping (QuestionAttempt) -> Void) -> any QuizEngine, QuizGenerationUnavailableError>
    }

    /// 環境変数 `environment` から、外部の LLM の API キーを読んで返す。キーの無いモデルは含めない。
    ///
    /// OpenAI は `OPENAI_API_KEY`、Gemini は `GEMINI_API_KEY` から読む (owner の Mac の `~/.env.1password` の宣言と同じ名前)。空の値は無いものとする。
    func qualityCheckAPIKeys(environment: [String: String]) -> [QuizGenerationModel: String] {
        [
            .openAI: environment["OPENAI_API_KEY"],
            .gemini: environment["GEMINI_API_KEY"],
        ]
        .compactMapValues { $0?.isEmpty == false ? $0 : nil }
    }

    /// `options` が選んだ、動かす問いの作り方を、動かす順に返す。
    ///
    /// 偽のモデルの時は、本文の文字列の入力 1 つだけを返す (偽のモデルは入力を見分けないため)。
    /// 本物のモデルの時は、モデルごと (`options.quizGenerationModels` の順)・入力ごと (`QuizGenerationInput.allCases` の順) に返す。
    /// 端末内のモデルが使えるかは実物の値 (`SystemLanguageModel.default.isAvailable`) で決め、OpenAI と Gemini には `apiKeys` のキーを渡す。
    func qualityCheckCombinations(options: QualityCheckOptions, apiKeys: [QuizGenerationModel: String]) -> [QualityCheckCombination] {
        guard !options.usesFakeModel else {
            return [
                QualityCheckCombination(
                    quizGenerationInput: .pageText,
                    quizGenerationModelName: qualityCheckFakeModelName,
                    checkAvailabilityAndMakeQuizEngineMaker: { .success({ _, _ in PageQuotingQuizEngine() }) }
                )
            ]
        }
        return options.quizGenerationModels.flatMap { quizGenerationModel in
            QuizGenerationInput.allCases.map { quizGenerationInput in
                QualityCheckCombination(
                    quizGenerationInput: quizGenerationInput,
                    quizGenerationModelName: quizGenerationModel.rawValue,
                    checkAvailabilityAndMakeQuizEngineMaker: {
                        let quizGenerationModelState = quizGenerationModelState(
                            quizGenerationModel: quizGenerationModel,
                            isOnDeviceModelAvailable: SystemLanguageModel.default.isAvailable,
                            apiKey: apiKeys[quizGenerationModel]
                        )
                        if let unavailableReason = quizGenerationUnavailableReason(
                            quizGenerationInput: quizGenerationInput,
                            quizGenerationModel: quizGenerationModel,
                            isModelAvailable: quizGenerationModelState.isModelAvailable,
                            acceptsImages: quizGenerationModelState.acceptsImages
                        ) {
                            return .failure(QuizGenerationUnavailableError(reason: unavailableReason))
                        }
                        return .success({ capturedPageImages, recordQuestionAttempt in
                            FoundationModelsQuizEngine(
                                quizGenerationInput: quizGenerationInput,
                                quizGenerationModel: quizGenerationModel,
                                currentReadingPageImages: capturedPageImages,
                                apiKey: apiKeys[quizGenerationModel],
                                recordQuestionAttempt: recordQuestionAttempt
                            )
                        })
                    }
                )
            }
        }
    }
#endif
