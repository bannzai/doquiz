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
        var quizGenerationModels: [QuizGenerationModel] = [.onDevice, .openAI, .gemini, .claudeHaiku, .claudeOpus, .privateCloudCompute]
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
        /// 動かす問いを作る時の入力。既定は全部 (入力ごとの出来を同じ録画で比べるため)。
        var quizGenerationInputs: [QuizGenerationInput] = QuizGenerationInput.allCases
        /// 問いを作るモデルへの指示の文の候補。書いた順に動かす。既定は配るビルドの候補だけ (候補を比べない時は、配るビルドの文を確かめるため)。
        var questionPromptCandidates = [releasedQuestionPromptCandidate]
        /// 答えを判定するモデルへの指示の文の候補。書いた順に動かす。既定は配るビルドの候補だけ (理由は `questionPromptCandidates` と同じ)。
        var judgementPromptCandidates = [releasedJudgementPromptCandidate]
        /// true の時は見本の録画から問いを作る。既定は true (判定の見本だけを繰り返す時に、録画の通し (端末内のモデルで約 20 分) を飛ばせるようにするため、引数で false にできる)。
        var runsRecordings = true
        /// true の時は答えの判定の見本 (`judgementSamples`) を判定する。既定は true (録画の通しだけを繰り返す時に飛ばせるようにするため、引数で false にできる)。
        var runsJudgementSamples = true
        /// 判定の見本 1 件を判定する回数。既定の理由は `qualityCheckDefaultJudgementRepetitions`。
        var judgementRepetitions = qualityCheckDefaultJudgementRepetitions
        /// 本文から大量に問いを作る時の、本文の一覧 (`sources.json`) と本文 (`texts/`) のディレクトリ。nil の時は録画と判定の見本を動かす。
        ///
        /// 指定した時は録画と判定の見本を動かさず、本文の文字列から `corpusQuizGenerationModel` (`--fake-model` の時は偽のモデル) だけで問いを作り、採点しない
        /// (従量課金の外部の API を、問いを作るモデルとして名指しした時のほかに大量に呼ばないため。issue https://github.com/bannzai/doquiz/issues/186 の「手段を選ぶ時の制約」)。
        var corpusDirectoryURL: URL?
        /// 本文から問いを作るモデル。`qualityCheckCorpusQuizGenerationModels` のどれか。
        /// 既定は端末内のモデル (署名の無いビルドでも使え、従量課金でないため。PCC は開発用の署名をしたビルドでしか使えない。`documents/quality-check-macos.md` の「署名」)。
        var corpusQuizGenerationModel = QuizGenerationModel.onDevice
        /// 本文から問いを作る読書の数の上限 (`qualityCheckCorpusReadings` の並びの先頭から)。nil の時は全部。所要時間を測る試しの実行で使う。
        var corpusReadingLimit: Int?
        /// 本文から問いを作る時に、1 回にモデルに渡す本文の文字数の上限 (`planQuestions` の `characterLimit`)。nil の時は配るビルドと同じく端末内のモデルの量から決める
        /// (`pageTextCharacterLimit`)。端末内のモデルの無い Mac (GitHub Actions の runner) で、別の Mac と同じ本文の区切りで作るために指定する。
        var corpusCharacterLimit: Int?
        /// 実機から送られたフィードバックのファイル (zip) か、それを展開したディレクトリ。指定した時は、見本の録画と判定の見本を動かさず、
        /// フィードバックの動画から問いを作り直して `feedback-report.json`・`feedback-report.txt` を書く。既定は nil (指定しない)。
        var feedbackURL: URL?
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
    /// - `--inputs <名前,…>`: 問いを作る時の入力を `QuizGenerationInput` の生の値で絞る (例: `pageText`)
    /// - `--question-prompt-candidates <名前,…>`: 問いを作る指示の文の候補を `QuestionPromptCandidate` の生の値で、書いた順に選ぶ (例: `original,singleQuestion`)
    /// - `--judgement-prompt-candidates <名前,…>`: 答えを判定する指示の文の候補を `JudgementPromptCandidate` の生の値で、書いた順に選ぶ
    /// - `--judgement-repetitions <回数>`: 判定の見本 1 件を判定する回数 (1 以上)
    /// - `--skip-recordings`: 見本の録画から問いを作らない
    /// - `--skip-judgement-samples`: 答えの判定の見本を判定しない (`--skip-recordings` と同時には指定できない)
    /// - `--corpus <ディレクトリ>`: 録画と判定の見本の代わりに、本文の一覧と本文のディレクトリ (例: `QualityCheckCorpus`) から問いを作る。
    ///   外部の LLM を呼ばないため、モデル・採点・入力・録画・判定の見本の引数 (`--models`・`--grader-model`・`--inputs`・`--recordings`・`--skip-recordings`・
    ///   `--skip-judgement-samples`・`--judgement-prompt-candidates`・`--judgement-repetitions`) と、フィードバックの動画 (`--feedback`) とは同時に指定できない
    /// - `--corpus-reading-limit <数>`: 本文から問いを作る読書の数の上限 (1 以上。`--corpus` と一緒に指定する)
    /// - `--corpus-model <名前>`: 本文から問いを作るモデルを `QuizGenerationModel` の生の値で選ぶ (`qualityCheckCorpusQuizGenerationModels` のどれか。`--corpus` と一緒に指定する)
    /// - `--corpus-character-limit <数>`: 本文から問いを作る時に 1 回に渡す本文の文字数の上限 (1 以上。`--corpus` と一緒に指定する)
    /// - `--feedback <zip かディレクトリ>`: 実機から送られたフィードバックの動画から問いを作り直す (見本の録画と判定の見本は動かさない)
    func qualityCheckOptions(arguments: [String]) throws -> QualityCheckOptions {
        var options = QualityCheckOptions()
        var restArguments = arguments[...]
        var givenArguments: Set<String> = []
        while let argument = restArguments.popFirst() {
            givenArguments.insert(argument)
            switch argument {
            case "--fake-model":
                options.usesFakeModel = true
            case "--skip-recordings":
                options.runsRecordings = false
            case "--skip-judgement-samples":
                options.runsJudgementSamples = false
            case "--recordings", "--output", "--models", "--grader-model", "--commit", "--question-kinds", "--inputs", "--question-prompt-candidates",
                "--judgement-prompt-candidates", "--judgement-repetitions", "--corpus", "--corpus-reading-limit", "--corpus-model", "--corpus-character-limit", "--feedback":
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
                    guard !options.quizGenerationModels.isEmpty else {
                        // 動かす組み合わせが 0 になり、報告を書かないまま成功で終わるため
                        throw QualityCheckArgumentError(description: "モデルが 1 つもありません")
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
                case "--inputs":
                    options.quizGenerationInputs = try qualityCheckRawValues(argument: argument, value: value)
                case "--question-prompt-candidates":
                    options.questionPromptCandidates = try qualityCheckRawValues(argument: argument, value: value)
                case "--judgement-prompt-candidates":
                    options.judgementPromptCandidates = try qualityCheckRawValues(argument: argument, value: value)
                case "--judgement-repetitions":
                    options.judgementRepetitions = try qualityCheckPositiveInteger(argument: argument, value: value)
                case "--corpus":
                    options.corpusDirectoryURL = URL(filePath: value)
                case "--corpus-reading-limit":
                    options.corpusReadingLimit = try qualityCheckPositiveInteger(argument: argument, value: value)
                case "--corpus-character-limit":
                    options.corpusCharacterLimit = try qualityCheckPositiveInteger(argument: argument, value: value)
                case "--corpus-model":
                    guard let corpusQuizGenerationModel = QuizGenerationModel(rawValue: value),
                        qualityCheckCorpusQuizGenerationModels.contains(corpusQuizGenerationModel)
                    else {
                        throw QualityCheckArgumentError(
                            description: "\(argument) は \(qualityCheckCorpusQuizGenerationModels.map(\.rawValue).sorted().joined(separator: "・")) のどれかにしてください: \(value)"
                        )
                    }
                    options.corpusQuizGenerationModel = corpusQuizGenerationModel
                case "--feedback":
                    options.feedbackURL = URL(filePath: value)
                default:
                    options.commitHash = value
                }
            default:
                throw QualityCheckArgumentError(description: "知らない引数です: \(argument)")
            }
        }
        if options.corpusDirectoryURL == nil,
            let corpusOnlyArgument = ["--corpus-reading-limit", "--corpus-model", "--corpus-character-limit"].first(where: givenArguments.contains)
        {
            throw QualityCheckArgumentError(description: "\(corpusOnlyArgument) は --corpus と一緒に指定してください")
        }
        if options.corpusDirectoryURL != nil {
            // 本文から作る問いは `--corpus-model` で名指ししたモデルか偽のモデルだけで作り、採点しない。ほかに外部の LLM を呼ぶ引数を受け付けないことで、指定し忘れても呼ばない形にする
            let conflictingArguments = givenArguments.intersection(qualityCheckArgumentsConflictingWithCorpus).sorted()
            guard conflictingArguments.isEmpty else {
                throw QualityCheckArgumentError(description: "--corpus と同時に指定できない引数です: \(conflictingArguments.joined(separator: ", "))")
            }
            return options
        }
        guard options.feedbackURL != nil || options.runsRecordings || options.runsJudgementSamples else {
            // 両方を飛ばすと何も動かさず報告も書かないまま成功で終わり、前の報告が残った出力先を今回の結果と読み違えるため
            throw QualityCheckArgumentError(description: "--skip-recordings と --skip-judgement-samples は同時に指定できません")
        }
        return options
    }

    /// 本文から問いを作る時に選べるモデル。全部のモデルを選べる (同じ本文から 6 つのモデルで問いを作って比べるため。issue https://github.com/bannzai/doquiz/issues/244 )。
    /// 従量課金の外部の API (OpenAI・Gemini・Claude) は、`--corpus-model` で名指しした時だけ呼ぶ。
    nonisolated let qualityCheckCorpusQuizGenerationModels = Set(QuizGenerationModel.allCases)

    /// `--corpus` と同時に指定できない引数 (理由は `QualityCheckOptions.corpusDirectoryURL`)。
    nonisolated let qualityCheckArgumentsConflictingWithCorpus: Set<String> = [
        "--models", "--grader-model", "--inputs", "--recordings", "--skip-recordings", "--skip-judgement-samples", "--judgement-prompt-candidates",
        "--judgement-repetitions", "--feedback",
    ]

    /// 引数 `argument` の値 `value` (生の値を「,」で区切った文) を、書いた順の値にして返す。知らない値があるか、値が 1 つも無い時は、その説明を投げる。
    func qualityCheckRawValues<Value: RawRepresentable<String>>(argument: String, value: String) throws -> [Value] {
        let values = try value.split(separator: ",").map { name in
            guard let parsedValue = Value(rawValue: String(name)) else {
                throw QualityCheckArgumentError(description: "\(argument) の知らない値です: \(name)")
            }
            return parsedValue
        }
        guard !values.isEmpty else {
            throw QualityCheckArgumentError(description: "\(argument) の値が 1 つもありません")
        }
        return values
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
        /// 問いを作るモデルへの指示の文の候補。
        let questionPromptCandidate: QuestionPromptCandidate
        /// この組み合わせが使えるかを確かめ、使える時は生成器の作り方 (足したページの画像と、問い 1 問ごとの結果を受け取る処理を受け取って生成器を返す) を、使えない時は理由を返す。
        ///
        /// 組み合わせを動かす直前に呼ぶ (モデルが使えるかを聞くだけで PCC のモデルを作るため、PCC を聞くのを PCC の番まで遅らせ、
        /// それより前の組み合わせの報告を先に書き出す)。
        let checkAvailabilityAndMakeQuizEngineMaker: () -> Result<([CGImage], @escaping (QuestionAttempt) -> Void) -> any QuizEngine, QuizGenerationUnavailableError>
    }

    /// 引数 `argument` の値 `value` を 1 以上の数として読んで返す。数でない時と 0 以下の時は `QualityCheckArgumentError` を投げる。
    func qualityCheckPositiveInteger(argument: String, value: String) throws -> Int {
        guard let positiveInteger = Int(value), positiveInteger > 0 else {
            throw QualityCheckArgumentError(description: "\(argument) は 1 以上の数にしてください: \(value)")
        }
        return positiveInteger
    }

    /// 環境変数 `environment` から、Claude を呼ぶアクセストークン (`ANTHROPIC_AUTH_TOKEN`) を読んで返す。無いか空の時は nil。
    ///
    /// アクセストークンは、GitHub Actions の Workload Identity Federation で交換した、短い時間だけ使える値
    /// (`.github/workflows/quality-check-corpus-claude.yml`)。アプリは Claude を App Attest で呼び、Mac の品質チェックでは使えないため
    /// (`documents/quality-check-macos.md` の「bannzai-mbp-3 で本物のモデルで動かす」)、本文から問いを作る比べ (issue https://github.com/bannzai/doquiz/issues/244 ) だけがこの値で呼ぶ。
    /// 変数の名前は Anthropic の SDK がアクセストークンを読む変数と同じ。
    func qualityCheckClaudeAuthToken(environment: [String: String]) -> String? {
        environment["ANTHROPIC_AUTH_TOKEN"].flatMap { $0.isEmpty ? nil : $0 }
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
    /// 本物のモデルの時は、モデルごと (`options.quizGenerationModels` の順)・問いを作る指示の文の候補ごと (`options.questionPromptCandidates` の順)・
    /// 入力ごと (`options.quizGenerationInputs` の順) に返す。
    /// 端末内のモデルが使えるかは実物の値 (`SystemLanguageModel.default.isAvailable`) で決め、OpenAI と Gemini には `apiKeys` のキーを渡す。
    func qualityCheckCombinations(options: QualityCheckOptions, apiKeys: [QuizGenerationModel: String]) -> [QualityCheckCombination] {
        guard !options.usesFakeModel else {
            return [
                QualityCheckCombination(
                    quizGenerationInput: .pageText,
                    quizGenerationModelName: qualityCheckFakeModelName,
                    questionPromptCandidate: releasedQuestionPromptCandidate,
                    checkAvailabilityAndMakeQuizEngineMaker: { .success({ _, _ in PageQuotingQuizEngine() }) }
                )
            ]
        }
        return options.quizGenerationModels.flatMap { quizGenerationModel in
            options.questionPromptCandidates.flatMap { questionPromptCandidate in
                options.quizGenerationInputs.map { quizGenerationInput in
                    QualityCheckCombination(
                        quizGenerationInput: quizGenerationInput,
                        quizGenerationModelName: quizGenerationModel.rawValue,
                        questionPromptCandidate: questionPromptCandidate,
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
                                    // 品質チェックは選んだモデルの出来を測るため、作り直さない
                                    fallbackQuizGenerationModel: nil,
                                    currentReadingPageImages: capturedPageImages,
                                    apiKey: apiKeys[quizGenerationModel],
                                    questionPromptCandidate: questionPromptCandidate,
                                    recordQuestionAttempt: recordQuestionAttempt
                                )
                            })
                        }
                    )
                }
            }
        }
    }
#endif
