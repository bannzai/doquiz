import Foundation
import Testing

@testable import Doquiz

/// 端末内のモデルに渡す依頼の文 (`makeQuestionPrompt`・`makeJudgementPrompt`) に、渡した本文と出題への希望が決めた形で入ることを確かめる。
@MainActor struct QuizPromptTests {
    /// 出題への希望と前の読書の本文がある時は、問いの作り方・希望・前に読んだ本文・今回読んだ本文の順に入る。
    @Test func 希望と前の読書の本文がある時は順に入る() {
        #expect(
            makeQuestionPrompt(
                questionKind: .written,
                currentReadingText: "今回の本文",
                previousReadingText: "前の本文",
                questionGuidance: "用語の定義を中心に",
                questionPromptCandidate: releasedQuestionPromptCandidate
            )
                == """
                \(makeQuestionKindRequest(questionKind: .written, questionPromptCandidate: releasedQuestionPromptCandidate))

                出題への希望: 用語の定義を中心に

                前に読んだ本文:
                前の本文

                今回読んだ本文:
                今回の本文
                """
        )
    }

    /// 出題への希望が無い (nil か空) 時と、前の読書の本文が空の時は、その行と節が入らない。
    @Test(arguments: [String?.none, ""])
    func 希望と前の読書の本文が無い時はその節が入らない(questionGuidance: String?) {
        #expect(
            makeQuestionPrompt(
                questionKind: .written,
                currentReadingText: "今回の本文",
                previousReadingText: "",
                questionGuidance: questionGuidance,
                questionPromptCandidate: releasedQuestionPromptCandidate
            )
                == """
                \(makeQuestionKindRequest(questionKind: .written, questionPromptCandidate: releasedQuestionPromptCandidate))

                今回読んだ本文:
                今回の本文
                """
        )
    }

    /// 出題への希望は、200 文字ちょうどならそのまま入り、201 文字なら先頭の 200 文字だけが入る。
    @Test func 出題への希望は200文字までが入る() {
        #expect(
            makeQuestionPrompt(
                questionKind: .written,
                currentReadingText: "今回の本文",
                previousReadingText: "",
                questionGuidance: String(repeating: "希", count: 200),
                questionPromptCandidate: releasedQuestionPromptCandidate
            ).contains("出題への希望: " + String(repeating: "希", count: 200) + "\n")
        )
        #expect(
            makeQuestionPrompt(
                questionKind: .written,
                currentReadingText: "今回の本文",
                previousReadingText: "",
                questionGuidance: String(repeating: "希", count: 200) + "望",
                questionPromptCandidate: releasedQuestionPromptCandidate
            ).contains("出題への希望: " + String(repeating: "希", count: 200) + "\n")
        )
    }

    /// 問いの作り方の文は、4 つの種類で互いに違い、要約の正誤の文には選択肢の 2 つの言葉が入る。
    @Test func 問いの作り方の文は種類ごとに違う() {
        #expect(
            Set(
                [QuestionKind.comprehension, .summaryTrueFalse, .fillInTheBlank, .written].map {
                    makeQuestionKindRequest(questionKind: $0, questionPromptCandidate: releasedQuestionPromptCandidate)
                }
            ).count == 4
        )
        #expect(makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: releasedQuestionPromptCandidate).contains("「正しい」"))
        #expect(makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: releasedQuestionPromptCandidate).contains("「誤り」"))
    }

    /// 要約の正誤は疑問文にしないよう、四択は選択肢に記号を付けないよう、穴埋めは本文の文を言い換えないよう頼む (issue #146 で観測した形を避けるため)。
    @Test func 問いの形を種類ごとに頼む() {
        #expect(makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: releasedQuestionPromptCandidate).contains("疑問文にしない"))
        #expect(makeQuestionKindRequest(questionKind: .comprehension, questionPromptCandidate: releasedQuestionPromptCandidate).contains("記号を付けない"))
        #expect(makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: releasedQuestionPromptCandidate).contains("言い換えない"))
    }

    /// 要約の正誤は、配るビルドの候補を含む全部の候補で、答えを書くよう頼む文にしないよう頼む
    /// (owner が実機で「…をすべて挙げてください。」を「正しい」「誤り」で答える問いを観測したため。issue https://github.com/bannzai/doquiz/issues/185 )。
    /// 頼まない種類 (四択・記述は頼む文末を問いの形として残す) には入れない。
    @Test(arguments: QuestionPromptCandidate.allCases)
    func 要約の正誤は答えを書くよう頼む文にしないよう全部の候補で頼む(questionPromptCandidate: QuestionPromptCandidate) {
        #expect(makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: questionPromptCandidate).contains("答えを書くよう頼む文にしない"))
        for questionKind in [QuestionKind.comprehension, .fillInTheBlank, .written] {
            #expect(!makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: questionPromptCandidate).contains("答えを書くよう頼む文にしない"))
        }
    }

    /// 判定を頼む文には、問いの文・模範の答え・根拠の引用・利用者の答えが、この順に 1 行ずつ入る。
    @Test func 判定を頼む文に問いと答えが入る() {
        #expect(
            makeJudgementPrompt(
                question: Question(
                    id: UUID(),
                    createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                    kind: .fillInTheBlank,
                    text: "吾輩は＿＿である",
                    choices: [],
                    modelAnswer: "猫",
                    evidenceQuote: "吾輩は猫である。",
                    readingSession: nil
                ),
                answerText: "ねこ",
                judgementPromptCandidate: .original
            )
                == """
                問い: 吾輩は＿＿である
                模範の答え: 猫
                根拠の本文: 吾輩は猫である。
                利用者の答え: ねこ
                """
        )
    }

    /// 判定を頼む文は、問いの文を入れない候補 (`pointsBeforeVerdictWithoutQuestionText`) の時だけ問いの行を入れず、ほかの行は同じ順に入る。
    @Test func 問いの文を入れない候補では問いの行が入らない() {
        let question = Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: .written,
            text: "長い問いの文",
            choices: [],
            modelAnswer: "模範",
            evidenceQuote: "根拠",
            readingSession: nil
        )
        #expect(
            makeJudgementPrompt(question: question, answerText: "答え", judgementPromptCandidate: .pointsBeforeVerdictWithoutQuestionText)
                == "模範の答え: 模範\n根拠の本文: 根拠\n利用者の答え: 答え"
        )
        #expect(
            JudgementPromptCandidate.allCases.filter { $0 != .pointsBeforeVerdictWithoutQuestionText }.allSatisfy {
                makeJudgementPrompt(question: question, answerText: "答え", judgementPromptCandidate: $0).hasPrefix("問い: 長い問いの文\n")
            }
        )
    }

    /// 合っていない場合を並べる候補の指示の文は、逆の意味・一部だけ・問いの写しを合っていないとするよう頼み、
    /// main の文 (`original`) は変えずに残し、`contradictionCheck` は main の文をそのまま使う。
    @Test func 判定の指示の文は逆の意味と一部だけを合っていないとする() {
        #expect(judgementInstructions(judgementPromptCandidate: .original).contains("同じ意味なら true、違う意味なら false"))
        #expect(judgementInstructions(judgementPromptCandidate: .contradictionCheck) == judgementInstructions(judgementPromptCandidate: .original))
        for judgementPromptCandidate in [JudgementPromptCandidate.listedMismatches, .pointsBeforeVerdict, .pointsBeforeVerdictWithoutQuestionText, .listedMismatchesWithSameMeaningExamples, .pointsBeforeVerdictWithSameMeaningExamples] {
            let instructions = judgementInstructions(judgementPromptCandidate: judgementPromptCandidate)
            #expect(instructions.contains("逆のこと"))
            #expect(instructions.contains("一部しか"))
            #expect(instructions.contains("問いの文をそのまま写しただけ"))
        }
    }

    /// 言い換えの例を足す候補は、`listedMismatches` の文を変えずに後ろへ、数字の書き方とおおよその量の語の違いを合っているとする例を足す
    /// (品質チェックで「四十冊ほど」に対する「40冊くらい」を合っていないとしたため)。ほかの候補にはこの例を入れない。
    @Test func 言い換えの例を足す候補は数字の書き方の違いを合っているとする() {
        let listedInstructions = judgementInstructions(judgementPromptCandidate: .listedMismatches)
        let exampleInstructions = judgementInstructions(judgementPromptCandidate: .listedMismatchesWithSameMeaningExamples)
        #expect(exampleInstructions.hasPrefix(listedInstructions))
        #expect(judgementInstructions(judgementPromptCandidate: .pointsBeforeVerdictWithSameMeaningExamples) == exampleInstructions)
        #expect(exampleInstructions.contains("「三十人」と「30人」"))
        #expect(exampleInstructions.contains("「ほど」「くらい」"))
        #expect(!listedInstructions.contains("「三十人」と「30人」"))
        #expect(!judgementInstructions(judgementPromptCandidate: .original).contains("「三十人」と「30人」"))
    }

    /// 言い換えの例を並べる候補 (`pointsBeforeVerdictWithParaphraseExamples`) は、合っていない場合を逆・否定・関係が無い・空に絞り
    /// (一部だけの答えを合っていないとする文を入れない)、例に挙げる語 (「」の中) は判定の見本の答えと模範の答えに無い
    /// (見本の答えを書き写すと、品質チェックでの回数が実際より良く出るため)。
    @Test func 言い換えの例を並べる候補の例の語は判定の見本に無い() {
        let instructions = judgementInstructions(judgementPromptCandidate: .pointsBeforeVerdictWithParaphraseExamples)
        #expect(instructions.contains("逆のこと"))
        #expect(instructions.contains("「三十人」と「30人」"))
        #expect(!instructions.contains("一部しか"))
        let exampleWords = instructions.split(separator: "「").dropFirst().compactMap { $0.split(separator: "」").first.map(String.init) }
        #expect(exampleWords.count >= 10)
        #expect(
            exampleWords.filter { exampleWord in
                (judgementSamples.map(\.answerText) + judgementSampleQuestions.map(\.modelAnswer)).contains { $0.contains(exampleWord) }
            } == []
        )
    }

    /// 読みやすい問いを頼む候補 (`readableQuestion`) は、`singleQuestion` の文の後ろに足し、四択と記述を疑問文にするよう頼み、
    /// 穴埋めは `singleQuestion` (main) の文のまま (本文の 1 文を写す形を変えないため)。穴埋めでない種類は空欄を入れないよう頼み、指示の文は穴埋めに触れない。
    @Test func 読みやすい問いを頼む候補は四択と記述を疑問文にするよう頼む() {
        for questionKind in [QuestionKind.comprehension, .written] {
            let request = makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion)
            #expect(request.hasPrefix(makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)))
            #expect(request.contains("「か。」で終わる疑問文にする"))
            #expect(!makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion).contains("「か。」で終わる疑問文にする"))
        }
        #expect(makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: .readableQuestion).contains("本文の文をそのまま写さず"))
        #expect(
            makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: .readableQuestion)
                == makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: .original)
        )
        for questionKind in [QuestionKind.comprehension, .written, .summaryTrueFalse] {
            #expect(makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion).contains("questionText に空欄「＿＿」を入れない"))
        }
        let instructions = questionInstructions(questionPromptCandidate: .readableQuestion)
        #expect(instructions.hasPrefix(questionInstructions(questionPromptCandidate: .singleQuestion)))
        #expect(instructions.contains("主語や対象を省かずに書く"))
        #expect(!instructions.contains("穴埋め"))
    }

    /// 答えが 1 つに決まる問いを頼む候補 (`answerableQuestion`) は、四択・記述・穴埋めに指定を足し、要約の正誤と指示の文は `readableQuestion` のまま。
    /// 四択は理由を聞かないよう頼んで「なぜ」を例に出さず (`readableQuestion` は例に出す)、正解を 1 つにし長さをそろえるよう、
    /// 記述は本文に理由の無い「なぜ」を聞かず、模範の答えを写しの検査の字数までにするよう、穴埋めは句と数・固有名を空欄にしないよう頼む (issue 186 の品質チェックで多かった悪い問いの類型)。
    @Test func 答えが1つに決まる問いを頼む候補は種類ごとの指定を足す() {
        for questionKind in [QuestionKind.written, .fillInTheBlank] {
            let request = makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .answerableQuestion)
            #expect(request.hasPrefix(makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion)))
            #expect(request != makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .readableQuestion))
        }
        #expect(
            makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: .answerableQuestion)
                == makeQuestionKindRequest(questionKind: .summaryTrueFalse, questionPromptCandidate: .readableQuestion)
        )
        let comprehensionRequest = makeQuestionKindRequest(questionKind: .comprehension, questionPromptCandidate: .answerableQuestion)
        #expect(comprehensionRequest.contains("理由を聞く問いにしない"))
        #expect(!comprehensionRequest.contains("「なぜ」"))
        #expect(makeQuestionKindRequest(questionKind: .comprehension, questionPromptCandidate: .readableQuestion).contains("「なぜ」"))
        #expect(comprehensionRequest.contains("「か。」で終わる疑問文にする"))
        #expect(comprehensionRequest.contains("同じくらいの長さにする"))
        let writtenRequest = makeQuestionKindRequest(questionKind: .written, questionPromptCandidate: .answerableQuestion)
        #expect(writtenRequest.contains("本文に理由が書かれていないことを「なぜ」で聞かない"))
        #expect(writtenRequest.contains("\(copiedModelAnswerCharacterCount) 文字までの自分の言葉で書く"))
        #expect(makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: .answerableQuestion).contains("数字・人名・地名は空欄にしない"))
        #expect(questionInstructions(questionPromptCandidate: .answerableQuestion) == questionInstructions(questionPromptCandidate: .readableQuestion))
    }

    /// 短い問いの文を頼む候補 (`singleQuestion`) は、四択・要約の正誤・記述に長さの指定を足し、穴埋めは main の文のまま (本文の 1 文を写す形を変えないため)。
    @Test func 短い問いを頼む候補は穴埋めの文を変えない() {
        #expect(
            makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: .singleQuestion)
                == makeQuestionKindRequest(questionKind: .fillInTheBlank, questionPromptCandidate: .original)
        )
        for questionKind in [QuestionKind.comprehension, .summaryTrueFalse, .written] {
            let request = makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .singleQuestion)
            #expect(request != makeQuestionKindRequest(questionKind: questionKind, questionPromptCandidate: .original))
            #expect(request.contains("\(verboseQuestionTextCharacterLimit) 文字まで"))
        }
        #expect(questionInstructions(questionPromptCandidate: .singleQuestion).contains("前置きを書き写さない"))
    }

    /// 配るビルド (開発者メニューの無いビルド) は、開発者メニューで選んで保存した候補があっても、配るビルドの候補を使う。
    @Test func 配るビルドは保存した候補を見ない() {
        let selection = promptCandidateSelection(
            storedQuestionPromptCandidate: .original,
            storedJudgementPromptCandidate: .original,
            hasDeveloperMenu: false
        )
        #expect(selection.question == releasedQuestionPromptCandidate)
        #expect(selection.judgement == releasedJudgementPromptCandidate)
    }

    /// 開発者メニューのあるビルドは、保存した候補を使い、保存していない時は配るビルドの候補を使う。
    @Test func 開発者メニューのあるビルドは保存した候補を使う() {
        let storedSelection = promptCandidateSelection(
            storedQuestionPromptCandidate: .original,
            storedJudgementPromptCandidate: .listedMismatches,
            hasDeveloperMenu: true
        )
        #expect(storedSelection.question == .original)
        #expect(storedSelection.judgement == .listedMismatches)
        let defaultSelection = promptCandidateSelection(storedQuestionPromptCandidate: nil, storedJudgementPromptCandidate: nil, hasDeveloperMenu: true)
        #expect(defaultSelection.question == releasedQuestionPromptCandidate)
        #expect(defaultSelection.judgement == releasedJudgementPromptCandidate)
    }

    /// 答えの形だけで合っていないと決めるのは、空か 2 文字以上の文の区切りの記号だけの答え・数字でも大文字でもない同じ 1 文字が 3 回以上並ぶだけの答え・
    /// 問いの文を写した答えで、短い答え・言い換え・ほかの記号・1 文字の区切りの記号・大文字の略語は決めない。
    @Test(arguments: [
        ("", true),
        ("  ", true),
        ("。。。", true),
        ("？？？", true),
        ("あああああ", true),
        ("ｗｗｗ", true),
        ("吾輩は ＿＿ である。", true),
        ("いい", false),
        ("あ", false),
        ("猫", false),
        ("吾輩は猫である。", false),
        ("asdfghjkl", false),
        ("111", false),
        ("０００", false),
        ("+", false),
        ("○", false),
        ("%", false),
        ("＃", false),
        ("。", false),
        ("DDD", false),
        ("ＡＡＡ", false),
    ])
    func 答えの形だけで合っていないと決める(answerText: String, isMismatch: Bool) {
        #expect(
            answerFormMismatch(
                question: Question(
                    id: UUID(),
                    createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                    kind: .fillInTheBlank,
                    text: "吾輩は＿＿である。",
                    choices: [],
                    modelAnswer: "猫",
                    evidenceQuote: "吾輩は猫である。",
                    readingSession: nil
                ),
                answerText: answerText
            ) == isMismatch
        )
    }

    /// 模範の答えと同じ答えは、句読点だけ・同じ 1 文字の並びでも合っていないと決めず、違う句読点だけの答えは決める
    /// (PR https://github.com/bannzai/doquiz/pull/184 のレビューで、模範の答えが記号の時に同じ記号の答えを合っていないとすると指摘された)。
    /// 記号の答え (「+」) は模範の答えと違っても形では決めない (模範の答え「プラス」と同じ意味になり得るため)。
    @Test(arguments: [
        ("？", "？", false), ("？", "！！", true), ("ーーー", "ーーー", false), ("長い", "ーーー", true), ("猫", "あああ", true), ("いい", "ーーー", true), ("プラス", "+", false), ("正しい", "○", false), ("ははは", "ハハハ", false), ("笑う", "ハハハ", true),
    ])
    func 模範の答えと同じ答えは形で決めない(modelAnswer: String, answerText: String, isMismatch: Bool) {
        #expect(
            answerFormMismatch(
                question: Question(
                    id: UUID(),
                    createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                    kind: .fillInTheBlank,
                    text: "正解の記号は＿＿である。",
                    choices: [],
                    modelAnswer: modelAnswer,
                    evidenceQuote: "正解の記号は\(modelAnswer)である。",
                    readingSession: nil
                ),
                answerText: answerText
            ) == isMismatch
        )
    }

    /// 答えの形の検査を使うのは、main の判定 (`original`) 以外の候補。
    @Test func 答えの形の検査はoriginal以外で使う() {
        #expect(JudgementPromptCandidate.allCases.filter { !$0.checksAnswerFormBeforeModel } == [.original])
    }
}
