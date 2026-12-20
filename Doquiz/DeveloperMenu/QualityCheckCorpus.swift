#if DEBUG
    import Foundation
    #if compiler(>=6.4)
        import DoquizClaude
        import FoundationModels
    #endif

    /// 品質チェックの本文の一覧 (`QualityCheckCorpus/sources.json`。`scripts/collect-quality-check-corpus.py` が書く) の 1 件のうち、品質チェックが読む値。
    ///
    /// 出典の URL・利用の条件・確かめた日は一覧のファイルが正で、品質チェックは読まない (JSON のほかのキーは読み飛ばす)。
    nonisolated struct QualityCheckCorpusSource: Codable, Equatable {
        /// 本文の ID。本文のファイルは一覧と同じディレクトリの `texts/<id>.txt`。
        let id: String
    }

    /// 本文 1 件を区切った、読書 1 回分の本文。
    nonisolated struct QualityCheckCorpusReading: Equatable {
        /// 読書の ID (`<本文の ID>#<本文の中で区切った順の番号 (0 から)>`)。報告の問いがどの本文から作られたかを、この ID で引く。
        let id: String
        /// 今回の読書の本文。
        let text: String
        /// 同じ本文の 1 つ前の読書の本文。本文の最初の読書では空。
        let previousText: String
        /// 出題する問いの種類 (`planQuestions` に渡す。先頭から順に割り当てる)。
        let questionKinds: [QuestionKind]
    }

    /// 本文を区切る読書 1 回の文字数の目安。本文ごとに先頭からこの順に繰り返して使う。
    ///
    /// 長い読書 (問い 10 問) だけでなく、owner が実機で見た「問い 1 / 1」のような短い読書 (問い 1〜2 問) の問いも数に入れるため、
    /// 問いの数の上限 (`maximumQuestionCount` の 10 問 = 8000 文字) と、その半分と、問い 2 問の大きさを混ぜた。
    nonisolated let qualityCheckCorpusReadingCharacterCounts = [8000, 4000, 1600]

    /// 本文の一覧 `sources` と、ID から本文を返す `text` から、読書を返す。
    ///
    /// - 本文は段落 (改行で区切った行) の切れ目で、`qualityCheckCorpusReadingCharacterCounts` の文字数を超えない所まで 1 回の読書にする。1 段落だけで超える時は、その段落を 1 回の読書にする
    /// - 並びは、各本文の 1 回目の読書を `sources` の順に並べ、次に 2 回目を並べる、の順 (先頭から何件かだけ動かしても、多くの本文から問いが作られるため)
    /// - 問いの種類は、`questionKinds` を並びの中の位置の数だけ先頭からずらしたもの (短い読書でも、どの種類も同じくらいの数が出るため)
    /// - `previousText` は同じ本文の 1 つ前の読書の本文
    func qualityCheckCorpusReadings(sources: [QualityCheckCorpusSource], text: (String) throws -> String, questionKinds: [QuestionKind]) rethrows -> [QualityCheckCorpusReading] {
        let readingTextsBySource = try sources.map { source in
            (source.id, qualityCheckCorpusReadingTexts(text: try text(source.id)))
        }
        // 本文が 1 件も無い時は読書も無い
        return (0..<(readingTextsBySource.map(\.1.count).max() ?? 0)).flatMap { readingIndex in
            readingTextsBySource.compactMap { sourceID, readingTexts in
                readingIndex < readingTexts.count ? (sourceID, readingIndex, readingTexts) : nil
            }
        }
        .enumerated().map { position, element in
            let (sourceID, readingIndex, readingTexts) = element
            return QualityCheckCorpusReading(
                id: "\(sourceID)#\(readingIndex)",
                text: readingTexts[readingIndex],
                previousText: readingIndex == 0 ? "" : readingTexts[readingIndex - 1],
                questionKinds: questionKinds.isEmpty
                    ? []
                    : Array(questionKinds[(position % questionKinds.count)...] + questionKinds[..<(position % questionKinds.count)])
            )
        }
    }

    /// 本文 `text` を段落の切れ目で区切った、読書ごとの本文を返す。区切り方は `qualityCheckCorpusReadings` のとおり。空の段落は除く。
    func qualityCheckCorpusReadingTexts(text: String) -> [String] {
        var readingTexts: [String] = []
        var paragraphs: [String] = []
        for paragraph in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }).filter({ !$0.isEmpty }) {
            if !paragraphs.isEmpty,
                (paragraphs + [paragraph]).joined(separator: "\n").count
                    > qualityCheckCorpusReadingCharacterCounts[readingTexts.count % qualityCheckCorpusReadingCharacterCounts.count]
            {
                readingTexts.append(paragraphs.joined(separator: "\n"))
                paragraphs = []
            }
            paragraphs.append(paragraph)
        }
        return paragraphs.isEmpty ? readingTexts : readingTexts + [paragraphs.joined(separator: "\n")]
    }

    /// 本文から作ろうとした問い 1 問の結果。品質チェックの `corpus-attempts.jsonl` の 1 行。
    nonisolated struct QualityCheckCorpusAttempt: Codable, Equatable {
        /// 問いを作った読書の ID (`QualityCheckCorpusReading.id`)。
        let readingID: String
        /// 問いを作る指示の文の候補。
        let questionPromptCandidate: QuestionPromptCandidate
        /// 読書の中の問いの位置 (`planQuestions` が返した順。0 から)。
        let questionPlanIndex: Int
        /// 作ろうとした問いの種類 (`planQuestions` が割り当てた種類)。
        let questionKind: QuestionKind
        /// 結果。
        let status: QualityCheckCorpusAttemptStatus
        /// モデルが返した問いの文。失敗した時は nil。
        let questionText: String?
        /// モデルが返した選択肢。失敗した時は nil。
        let choices: [String]?
        /// モデルが返した模範の答え。失敗した時は nil。
        let modelAnswer: String?
        /// モデルが返した根拠の引用。失敗した時は nil。
        let evidenceQuote: String?
        /// 検査 (`questionRejectionReason`) で捨てた理由。捨てなかった時は nil。
        let rejectionReason: QuestionRejectionReason?
        /// 失敗した時の説明。失敗しなかった時は nil。
        let errorDescription: String?
        /// モデルに渡した今回の読書の本文 (`planQuestions` の `currentReadingText`)。
        let currentReadingText: String
        /// モデルに渡した前の読書の本文 (`planQuestions` の `previousReadingText`)。
        let previousReadingText: String
        /// この問いを作るのにかかった秒数 (前の問いの結果を受け取ってから、この問いの結果を受け取るまで)。
        let seconds: Double
        /// この問いを作るのにモデルが使った入力のトークンの数 (`LanguageModelSession.usage`)。問いを作るセッションを受け取れなかった時と偽のモデルの時は nil。
        /// モデルが数を返さない時は nil にならず、セッションの `usage` の値をそのまま書く (2026-12-20 の測定の 4 つの従量課金のモデルでは、703 問の全部が 0 でない数だった)。
        /// 問い 1 問の費用を求めるため (issue https://github.com/bannzai/doquiz/issues/244 )。
        var inputTokenCount: Int?
        /// この問いを作るのにモデルが使った出力のトークンの数 (考える過程のトークンを含む)。nil の時は `inputTokenCount` と同じ。
        var outputTokenCount: Int?
    }

    /// 本文から問いを作った実行の条件。出力先に 1 つ書き、止まった実行の結果を続けて使ってよいかを、次の実行が照らし合わせる
    /// (条件が違う結果が混ざると、前の指示の文や偽のモデルの問いを、今回の数として数えるため)。
    ///
    /// 指示の文の候補と読書の数は含めない。候補は結果 1 問ごとに持ち (`QualityCheckCorpusAttempt.questionPromptCandidate`)、読書の数は増やしながら続けるため。
    nonisolated struct QualityCheckCorpusConditions: Codable, Equatable {
        /// 問いを作るモデル (`QuizGenerationModel` の生の値か、偽のモデルの時は `qualityCheckFakeModelName`)。
        let quizGenerationModel: String
        /// 実行したリポジトリの commit (指示の文・検査・本文の版)。渡されなかった時は nil。
        let commitHash: String?
        /// 作る問いの種類。
        let questionKinds: [QuestionKind]
        /// 1 回にモデルに渡す本文の文字数の上限 (`planQuestions` の `characterLimit`)。モデルを替えても同じ本文の区切りで比べるため、条件に含める。
        /// この値を記録する前の結果を読む時は nil。
        var characterLimit: Int?
    }

    /// 出力先にある条件 `recorded` の結果を、条件 `current` の実行で続けて使えない時に投げるエラー。
    nonisolated struct QualityCheckCorpusConditionsMismatchError: Error, Equatable {
        /// 出力先の結果を作った条件。条件の記録が無い時は nil。
        let recorded: QualityCheckCorpusConditions?
        /// 今回の実行の条件。
        let current: QualityCheckCorpusConditions
    }

    /// 本文から作ろうとした問い 1 問の結果の種類。
    nonisolated enum QualityCheckCorpusAttemptStatus: String, Codable {
        /// 検査を通り、利用者に出る問い。
        case accepted
        /// モデルが返したが、検査で捨てた問い。
        case rejected
        /// モデルが問いを返せなかった。
        case failed
    }

    /// 読書 `reading` から指示の文の候補 `questionPromptCandidate` で問いを作った結果を、問い 1 問ごとに返す。
    ///
    /// `makeQuestions` は、問い 1 問ごとの結果とその問いに使ったトークンの数 (数が無い時は nil) を受け取る処理を受け取り、読書の本文から問いを作って、
    /// その処理に `planQuestions` の順で結果を渡す (実物は `FoundationModelsQuizEngine.makeQuestions`)。問いを作るのに渡す本文は、ここで同じ引数 (`characterLimit`) で `planQuestions` を呼んで求める
    /// (`QuestionAttempt` が本文を持たないため。結果は `planQuestions` の順に 1 問 1 つ渡される: `collectAcceptableQuestions`)。
    /// 結果の数が `planQuestions` の数と違う時 (途中で中止された時) は、短い方までを返す。
    /// 冪等ではない: `makeQuestions` の結果と秒数は呼ぶたびに変わる。
    func qualityCheckCorpusAttempts(
        reading: QualityCheckCorpusReading,
        questionPromptCandidate: QuestionPromptCandidate,
        characterLimit: Int,
        makeQuestions: (@escaping (QuestionAttempt, QualityCheckTokenUsage?) -> Void) async -> Void
    ) async -> [QualityCheckCorpusAttempt] {
        let clock = ContinuousClock()
        var recordedAttempts: [(QuestionAttempt, Double, QualityCheckTokenUsage?)] = []
        var lastRecordedInstant = clock.now
        await makeQuestions { questionAttempt, tokenUsage in
            let now = clock.now
            recordedAttempts.append((questionAttempt, (now - lastRecordedInstant) / .seconds(1), tokenUsage))
            lastRecordedInstant = now
        }
        return zip(
            planQuestions(
                currentReadingPageTexts: [reading.text],
                previousReadingPageTexts: [reading.previousText],
                questionKinds: reading.questionKinds,
                characterLimit: characterLimit
            ),
            recordedAttempts
        )
        .enumerated().map { questionPlanIndex, element in
            let (questionPlan, (questionAttempt, seconds, tokenUsage)) = element
            let (status, question, rejectionReason, errorDescription): (QualityCheckCorpusAttemptStatus, Question?, QuestionRejectionReason?, String?) =
                switch questionAttempt {
                case .accepted(let question): (.accepted, question, nil, nil)
                case .rejected(let question, let rejectionReason): (.rejected, question, rejectionReason, nil)
                case .failed(let error): (.failed, nil, nil, String(describing: error))
                }
            return QualityCheckCorpusAttempt(
                readingID: reading.id,
                questionPromptCandidate: questionPromptCandidate,
                questionPlanIndex: questionPlanIndex,
                questionKind: questionPlan.questionKind,
                status: status,
                questionText: question?.text,
                choices: question?.choices,
                modelAnswer: question?.modelAnswer,
                evidenceQuote: question?.evidenceQuote,
                rejectionReason: rejectionReason,
                errorDescription: errorDescription,
                currentReadingText: questionPlan.currentReadingText,
                previousReadingText: questionPlan.previousReadingText,
                seconds: seconds,
                inputTokenCount: tokenUsage?.inputTokenCount,
                outputTokenCount: tokenUsage?.outputTokenCount
            )
        }
    }

    /// 問い 1 問を作るのにモデルが使ったトークンの数。
    nonisolated struct QualityCheckTokenUsage: Equatable {
        /// 入力のトークンの数。
        let inputTokenCount: Int
        /// 出力のトークンの数 (考える過程のトークンを含む)。
        let outputTokenCount: Int
    }

    /// 偽のモデルで本文から問いを作る時に `planQuestions` に渡す、1 回に渡す本文の文字数の上限。
    ///
    /// 偽のモデルは渡された本文の量で失敗しないため、上限は計画の形を確かめるのに足りればよく、端末内のモデルが使えない CI の runner でも
    /// 同じ値になるよう固定した。2048 は、1 問の区間 (読書の本文を問いの数で等分した区間。`characterCountPerQuestion` の 800 文字前後) を切り詰めず、
    /// 前の読書の本文も一緒に渡せる大きさとして選んだ。
    nonisolated let qualityCheckCorpusFakeCharacterLimit = 2048

    /// 偽のモデルで、読書 `reading` の問いを作る (CI で、本文から問いを作って報告を書く仕組みが壊れていないことを確かめるため)。
    ///
    /// `planQuestions` が決めた問い 1 問ごとに、渡された本文の最初の行を根拠の引用と模範の答えにした記述の問いを作り、
    /// 実物と同じく `collectAcceptableQuestions` で検査して、結果を `recordQuestionAttempt` に渡す。
    func makeQualityCheckCorpusFakeQuestions(reading: QualityCheckCorpusReading, characterLimit: Int, recordQuestionAttempt: (QuestionAttempt) -> Void) async {
        _ = try? await collectAcceptableQuestions(
            questionPlans: planQuestions(
                currentReadingPageTexts: [reading.text],
                previousReadingPageTexts: [reading.previousText],
                questionKinds: reading.questionKinds,
                characterLimit: characterLimit
            ),
            selectedQuestionKinds: reading.questionKinds,
            makeQuestion: { _, questionPlan in
                // 本文が空の区間は空の引用にし、実物と同じく検査で捨てる (偽のモデルが本文の無い問いを作らないため)
                let firstLine = String(questionPlan.currentReadingText.split(separator: "\n").first ?? "")
                return Question(
                    id: UUID(),
                    createdDateTime: .now,
                    kind: .written,
                    text: "この部分で述べられていることを書いてください。",
                    choices: [],
                    modelAnswer: firstLine,
                    evidenceQuote: firstLine,
                    readingSession: nil
                )
            },
            recordQuestionAttempt: recordQuestionAttempt
        )
    }

    /// 本文から作った問いの結果 `attempts` を、指示の文の候補ごと・問いの種類ごとの数の表にした文を返す。
    ///
    /// 候補は `attempts` に出た順、種類は `QuestionKind.allCases` の順に並べる。数は「予定した問い (`planQuestions` の数)・モデルが返した問い・
    /// 検査で捨てた問い・利用者に出る問い・失敗」で、捨てた理由ごとの数と、読書の数・問い 1 問の平均の秒数も書く。
    func qualityCheckCorpusReportText(attempts: [QualityCheckCorpusAttempt]) -> String {
        var questionPromptCandidates: [QuestionPromptCandidate] = []
        for attempt in attempts where !questionPromptCandidates.contains(attempt.questionPromptCandidate) {
            questionPromptCandidates.append(attempt.questionPromptCandidate)
        }
        return questionPromptCandidates.map { questionPromptCandidate in
            let candidateAttempts = attempts.filter { $0.questionPromptCandidate == questionPromptCandidate }
            return [
                "## 指示の文の候補: \(questionPromptCandidate.rawValue)",
                "",
                "読書: \(Set(candidateAttempts.map(\.readingID)).count) 回 / 問い 1 問の平均: \(qualityCheckNumberText(number: candidateAttempts.map(\.seconds).reduce(0, +) / Double(max(candidateAttempts.count, 1)))) 秒",
                "",
                "| 問いの種類 | 予定した問い | モデルが返した問い | 検査で捨てた問い | 利用者に出る問い | 失敗 |",
                "| --- | ---: | ---: | ---: | ---: | ---: |",
            ]
                + QuestionKind.allCases.map { questionKind in
                    qualityCheckCorpusCountsRow(name: questionKind.rawValue, attempts: candidateAttempts.filter { $0.questionKind == questionKind })
                }
                + [
                    qualityCheckCorpusCountsRow(name: "全部", attempts: candidateAttempts),
                    "",
                    "検査で捨てた理由: \(qualityCheckReasonCountsText(reasonNames: candidateAttempts.compactMap(\.rejectionReason?.rawValue)))",
                ]
        }
        .map { $0.joined(separator: "\n") }
        .joined(separator: "\n\n") + "\n"
    }

    /// `attempts` の数を、`qualityCheckCorpusReportText` の表の 1 行 (名前 `name`) にして返す。
    private func qualityCheckCorpusCountsRow(name: String, attempts: [QualityCheckCorpusAttempt]) -> String {
        let acceptedCount = attempts.count { $0.status == .accepted }
        let rejectedCount = attempts.count { $0.status == .rejected }
        return "| \(name) | \(attempts.count) | \(acceptedCount + rejectedCount) | \(rejectedCount) | \(acceptedCount) | \(attempts.count { $0.status == .failed }) |"
    }

    // PrivateCloudComputeLanguageModel と LanguageModelError は iOS 27・macOS 27 の SDK (Swift 6.4 以降) にしか無い (`QuizLanguageModel.swift` の `#if compiler(>=6.4)` の理由と同じ)
    #if compiler(>=6.4)
        /// 問いを作るのに失敗した時の error `error` が、モデルの利用の上限 (PCC の 1 日の上限か、呼ぶ頻度の上限か、OpenAI・Gemini の HTTP 429) に当たったことを表す時に、
        /// 上限が戻る日時 (`resetDate`。分からない時は nil) とモデルの説明 (`debugDescription`) を返す。上限に当たったのでない時は nil を返す。
        ///
        /// 上限に当たった後の問いは、本文の良し悪しと関係なく失敗するため、品質チェックはこの値で実行を止め、その読書の結果を書かない。
        nonisolated func qualityCheckModelUsageLimit(error: any Error) -> (resetDate: Date?, debugDescription: String)? {
            if case .quotaLimitReached(let quotaLimitReached)? = error as? PrivateCloudComputeLanguageModel.Error {
                return (quotaLimitReached.resetDate, quotaLimitReached.debugDescription)
            }
            if case .rateLimited(let rateLimited)? = error as? LanguageModelError {
                return (rateLimited.resetDate, rateLimited.debugDescription)
            }
            // OpenAI と Gemini は、呼ぶ頻度と使う量の上限に当たると HTTP 429 を返す
            // (OpenAI: https://developers.openai.com/api/docs/guides/error-codes の 429 の行、Gemini: https://aistudio.google.com/docs/api-errors の rate_limit_exceeded・quota_exceeded の 429。2026-12-20 に確認)
            if case .unexpectedStatus(statusCode: 429)? = error as? ChatCompletionsError {
                return (nil, "HTTP status 429")
            }
            return nil
        }
    #endif
    #if compiler(>=6.4)
        /// 本文から問いを作る比べで使う Claude のモデル (`quizGenerationModel` が `claudeHaiku` か `claudeOpus` の時) を、アクセストークン `authToken` で呼ぶ形にして返す。
        /// ほかのモデルの時は nil。
        ///
        /// モデルの名前と考え方 (考える量をモデルに任せる) は、配るビルドの `quizLanguageModel` と同じにし、認証だけを App Attest から替える
        /// (Mac の品質チェックは App Attest で呼べないため。`qualityCheckClaudeAuthToken`)。アクセストークンは `Authorization` で送り、
        /// アクセストークンで API を呼ぶ時に Anthropic が求める `anthropic-beta` の値 (`oauth-2025-04-20`) を付ける
        /// (Anthropic の TypeScript の SDK 1.22.0 の `lib/credentials/types.js` の `OAUTH_API_BETA_HEADER` と、`client.js` がアクセストークンの時にこの値を足す処理と同じ)。
        func qualityCheckClaudeLanguageModel(quizGenerationModel: QuizGenerationModel, authToken: String) -> (any LanguageModel)? {
            let auth = AuthMode.proxied(headers: ["Authorization": "Bearer \(authToken)", "anthropic-beta": "oauth-2025-04-20"])
            return switch quizGenerationModel {
            case .claudeHaiku: ClaudeLanguageModel(name: .haiku5_5, auth: auth)
            case .claudeOpus: ClaudeLanguageModel(name: .opus5_5, auth: auth)
            case .onDevice, .privateCloudCompute, .openAI, .gemini: nil
            }
        }
    #endif
#endif
