#if DEBUG
    import Foundation

    /// 採点役のモデル (`DoquizQualityCheck` の `gradeQuestion`) が、品質チェックで作った問い 1 問に付けた採点。
    ///
    /// 規則で決まらない 3 つの項目 (本文から答えられるか・問いと答えの形が合っているか・模範の答えが正しいか) と、本文と関係があるかを、
    /// 問いの根拠に近い正解の本文のページと比べて付ける。本文でない画面から作られたかは規則で決める (`QualityCheckQuestion.evidenceQuoteIsOnlyInNonBodyText`)。
    nonisolated struct QualityCheckQuestionGrade: Codable, Equatable {
        /// 採点したモデル (`QuizGenerationModel` の生の値)。
        let graderModel: String
        /// 本文を読めば答えられる問いか。
        let answerableFromText: Bool
        /// 問いの文と答えの形 (選択肢・正誤・穴埋め・記述) が合っているか。
        let questionMatchesAnswerForm: Bool
        /// 模範の答えが本文に照らして正しいか。
        let modelAnswerIsCorrect: Bool
        /// 問いが本文の内容と関係があるか。
        let relatedToText: Bool
        /// 採点役のモデルが書いた、採点の理由の短い文。
        let comment: String

        /// 4 つの項目のどれかが合っていないか。
        var hasProblem: Bool {
            !(answerableFromText && questionMatchesAnswerForm && modelAnswerIsCorrect && relatedToText)
        }
    }

    /// 品質チェックの合格の基準に対する、問いの作り方 (入力 × モデル) 1 つの結果。録画をまたいで合算する
    /// (1 回の読書の問いは本文の量で 4 問前後になり、録画 1 本ごとの割合では 1 問の違いで大きく動くため)。
    ///
    /// 基準の値と根拠は `documents/quality-check-macos.md` の「合格の基準」。
    nonisolated struct QualityCheckCriteriaResult: Codable, Equatable {
        /// 問いを作る時の入力。
        let quizGenerationInput: QuizGenerationInput
        /// 問いを作るモデル (`QualityCheckRun.quizGenerationModel`)。
        let quizGenerationModel: String
        /// 動かした録画の数 (飛ばした録画を除く)。
        let recordingCount: Int
        /// 問いが 0 問だった録画の数。
        let recordingWithoutQuestionCount: Int
        /// 作った問いの数 (検査を通った問い)。
        let questionCount: Int
        /// 本文でない画面から作られた問いの数 (`QualityCheckQuestion.evidenceQuoteIsOnlyInNonBodyText`)。
        let nonBodyQuestionCount: Int
        /// 根拠の引用が正解の本文に含まれる問いの数。
        let evidenceQuoteInCorrectTextCount: Int
        /// 採点役のモデルが採点できた問いの数。
        let gradedQuestionCount: Int
        /// 採点役のモデルが、4 つの項目のどれかが合っていないとした問いの数 (`QualityCheckQuestionGrade.hasProblem`)。
        let gradedProblemQuestionCount: Int
        /// 基準を満たさなかった項目の説明。基準を全部満たした時は空。
        let failedCriteria: [String]
    }

    /// 採点役のモデルに渡す本文の、問いの根拠のページの前と後ろに足すページの数。
    ///
    /// 1 にした理由: 本文のページは 190 文字ほど (`scripts/make-sample-reading-aozora-books.py` の PAGE_CHARACTER_LIMIT) で、前後 1 ページずつの 3 ページ (約 570 文字) は、
    /// 端末内のモデルの文脈の大きさ (4096 トークン) に問いと指示を足しても収まり、根拠の前後の話の流れも含むため。
    let qualityCheckGradingNeighborPageCount = 1

    /// 採点役のモデルに渡す本文を返す。正解の本文のページ `bodyPageTexts` のうち、根拠の引用 `evidenceQuote` があるページ
    /// (どのページにも無い時は、引用と一致の度合い (`sampleReadingMatchRate`) が最も高いページ) と、その前後 `qualityCheckGradingNeighborPageCount` ページをつないだ文。
    /// 本文全部を渡さないのは、端末内のモデルの文脈に収まらないため。`bodyPageTexts` が空の時は空の文を返す。
    func qualityCheckGradingPassage(bodyPageTexts: [String], evidenceQuote: String) -> String {
        guard
            let evidencePageIndex = bodyPageTexts.indices.first(where: { isEvidenceQuoteInReadingText(evidenceQuote: evidenceQuote, readingText: bodyPageTexts[$0]) })
                ?? bodyPageTexts.indices.max(by: {
                    sampleReadingMatchRate(text: evidenceQuote, correctText: bodyPageTexts[$0]) < sampleReadingMatchRate(text: evidenceQuote, correctText: bodyPageTexts[$1])
                })
        else {
            return ""
        }
        return bodyPageTexts[
            max(0, evidencePageIndex - qualityCheckGradingNeighborPageCount)...min(bodyPageTexts.count - 1, evidencePageIndex + qualityCheckGradingNeighborPageCount)
        ]
        .joined(separator: "\n")
    }

    /// 根拠の引用が正解の本文に含まれる問いの割合の下限。
    ///
    /// 0.9 にした理由: 問いの検査 (`questionRejectionReason`) は、根拠の引用が取り込んだ本文にあることを求める。
    /// 取り込んだ本文と正解の本文の違いは文字認識の読み違いで、見本の録画の一致の度合いは 0.96 前後 (2026-12-02 に bannzai-mbp-3 で main を動かした報告) のため、
    /// 引用に読み違いが入る問いを 10 問に 1 問まで許す。それより多いのは、本文でない画面や、本文に無い文から作った問いが混ざった時。
    let qualityCheckMinimumEvidenceQuoteInCorrectTextRate = 0.9

    /// 採点役のモデルが、4 つの項目のどれかが合っていないとした問いの割合の上限。
    ///
    /// 0.2 にした理由: 採点役のモデルも誤って採点するため、5 問に 1 問までの誤りは採点のぶれとして許す。
    /// owner が実機で見た結果 (2026-12-02 の「すごい精度がアホ」) は、半分を超える問いが本と関係が無いか形が合わない状態で、この上限で見つけられる。
    let qualityCheckMaximumGradedProblemRate = 0.2

    /// `runs` を問いの作り方 (入力 × モデル) ごとにまとめ、合格の基準に対する結果を、最初に出てきた順に返す。飛ばした組み合わせは含めない。
    ///
    /// 基準 (どれか 1 つでも満たさない時は不合格):
    /// 1. 問いが 0 問の録画が無い (読書を終えたのにクイズが出ない状態を見つけるため)
    /// 2. 本文でない画面から作られた問いが 0 問
    /// 3. 根拠の引用が正解の本文に含まれる問いの割合が `qualityCheckMinimumEvidenceQuoteInCorrectTextRate` 以上
    /// 4. 採点役のモデルが全部の問いを採点できていて、合っていない項目のある問いの割合が `qualityCheckMaximumGradedProblemRate` 以下
    func qualityCheckCriteriaResults(runs: [QualityCheckRun]) -> [QualityCheckCriteriaResult] {
        let checkedRuns = runs.filter { $0.status != .skipped }
        return checkedRuns.reduce(into: [String]()) { keys, run in
            let key = "\(run.quizGenerationInput.rawValue) × \(run.quizGenerationModel)"
            if !keys.contains(key) {
                keys.append(key)
            }
        }
        .map { combinationKey in
            let combinationRuns = checkedRuns.filter { "\($0.quizGenerationInput.rawValue) × \($0.quizGenerationModel)" == combinationKey }
            let questions = combinationRuns.flatMap(\.questions)
            let recordingWithoutQuestionCount = combinationRuns.filter(\.questions.isEmpty).count
            let nonBodyQuestionCount = questions.filter(\.evidenceQuoteIsOnlyInNonBodyText).count
            let evidenceQuoteInCorrectTextCount = questions.filter(\.evidenceQuoteIsInCorrectText).count
            let grades = questions.compactMap(\.grade)
            let gradedProblemQuestionCount = grades.filter(\.hasProblem).count
            return QualityCheckCriteriaResult(
                quizGenerationInput: combinationRuns[0].quizGenerationInput,
                quizGenerationModel: combinationRuns[0].quizGenerationModel,
                recordingCount: combinationRuns.count,
                recordingWithoutQuestionCount: recordingWithoutQuestionCount,
                questionCount: questions.count,
                nonBodyQuestionCount: nonBodyQuestionCount,
                evidenceQuoteInCorrectTextCount: evidenceQuoteInCorrectTextCount,
                gradedQuestionCount: grades.count,
                gradedProblemQuestionCount: gradedProblemQuestionCount,
                failedCriteria: (recordingWithoutQuestionCount > 0 ? ["問いが 0 問の録画が \(recordingWithoutQuestionCount) 本ある"] : [])
                + (nonBodyQuestionCount > 0 ? ["本文でない画面から作られた問いが \(nonBodyQuestionCount) 問ある"] : [])
                + (!questions.isEmpty && Double(evidenceQuoteInCorrectTextCount) / Double(questions.count) < qualityCheckMinimumEvidenceQuoteInCorrectTextRate
                    ? ["根拠の引用が本文にある問いが \(evidenceQuoteInCorrectTextCount) / \(questions.count) 問で、下限の \(qualityCheckMinimumEvidenceQuoteInCorrectTextRate) を下回る"]
                    : [])
                + (grades.count < questions.count ? ["採点役のモデルが採点できなかった問いが \(questions.count - grades.count) 問ある"] : [])
                + (!grades.isEmpty && Double(gradedProblemQuestionCount) / Double(grades.count) > qualityCheckMaximumGradedProblemRate
                    ? ["採点で合っていない項目のある問いが \(gradedProblemQuestionCount) / \(grades.count) 問で、上限の \(qualityCheckMaximumGradedProblemRate) を上回る"]
                    : [])
            )
        }
    }
#endif
