import Foundation
import Testing

@testable import Doquiz

/// 問いの検査 (`questionRejectionReason`) が、本文を読まずに答えられる問いと本文の写しを答えにした問い (issue https://github.com/bannzai/doquiz/issues/186 の品質チェックで、
/// 読んだ agent が悪い問いとした類型のうち規則で見分けられるもの) を捨て、似ているが悪くない問いを残すことを確かめる。
@MainActor struct QuestionAcceptanceAnswerTests {
    /// 本文の写しの検査に使う、40 字より長い本文の 1 文 (芥川龍之介「蜘蛛の糸」)。
    private let longSentence = "御釈迦様は極楽の蓮池のふちに立って、この一部始終をじっと見ていらっしゃいましたが、やがて犍陀多が血の池の底へ石のように沈んでしまいますと、悲しそうな御顔をなさりながら、またぶらぶら御歩きになり始めました。"

    /// 保存しない問いを作る。
    private func makeQuestion(kind: QuestionKind, text: String, choices: [String] = [], modelAnswer: String, evidenceQuote: String) -> Question {
        Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: kind,
            text: text,
            choices: choices,
            modelAnswer: modelAnswer,
            evidenceQuote: evidenceQuote,
            readingSession: nil
        )
    }

    /// `question` を、今回の本文 `currentReadingText` と前の本文 `previousReadingText` で、問いの種類を選んで検査し、捨てた理由を返す (残る時は nil)。
    private func rejectionReason(question: Question, currentReadingText: String, previousReadingText: String = "") -> QuestionRejectionReason? {
        questionRejectionReason(
            question: question,
            selectedQuestionKinds: QuestionKind.allCases,
            currentReadingText: currentReadingText,
            previousReadingText: previousReadingText
        )
    }

    /// 記述の模範の答えが、本文と同じ 40 字の続き (空白と改行を除く) を含めば捨て、39 字までなら残す (境界)。前の読書の本文の写しも捨てる。
    @Test func 記述の模範の答えが本文の40字の写しなら捨てる() {
        let copied40 = String(longSentence.prefix(40))
        let evidenceQuote = String(longSentence.prefix(10))
        #expect(copiedModelAnswerCharacterCount == 40)
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, text: "御釈迦様は何をしていたか。", modelAnswer: String(copied40.prefix(20)) + "\n " + String(copied40.dropFirst(20)), evidenceQuote: evidenceQuote),
                currentReadingText: longSentence
            ) == .modelAnswerCopiedFromReadingText
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, text: "御釈迦様は何をしていたか。", modelAnswer: String(longSentence.prefix(39)), evidenceQuote: evidenceQuote),
                currentReadingText: longSentence
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, text: "御釈迦様は何をしていたか。", modelAnswer: "見ていた。" + copied40, evidenceQuote: "犍陀多は糸を登った。"),
                currentReadingText: "犍陀多は糸を登った。",
                previousReadingText: longSentence
            ) == .modelAnswerCopiedFromReadingText
        )
    }

    /// 四択の正解の選択肢が本文の 40 字の写しなら捨てる。
    @Test func 四択の正解が本文の写しなら捨てる() {
        let copied40 = String(longSentence.prefix(40))
        let evidenceQuote = String(longSentence.prefix(10))
        #expect(
            rejectionReason(
                question: makeQuestion(
                    kind: .comprehension, text: "御釈迦様は何をしていたか。",
                    choices: [
                        copied40,
                        // 誤りの選択肢は正解と同じくらいの長さにし、正解だけが目立つ検査に当てない
                        "犍陀多は蜘蛛の糸を登り切って極楽へたどり着き、御釈迦様と蓮池のほとりで話をした。",
                        "御釈迦様は地獄の底を見下ろさずに、極楽の蓮池で咲いている蓮の花の香りをずっとかいでいた。",
                        "犍陀多は血の池から自力ではい上がり、針の山を越えてから極楽の門の前で御釈迦様を待っていた。",
                    ],
                    modelAnswer: copied40, evidenceQuote: evidenceQuote),
                currentReadingText: longSentence
            ) == .modelAnswerCopiedFromReadingText
        )
    }

    /// 要約の正誤の問いの文 10 字のうち、本文と同じ続きが 8 字 (80 パーセント) なら捨て、7 字なら残す (境界)。前の読書の本文の写しも捨てる。
    @Test func 要約の正誤の文のほとんどが本文の写しなら捨てる() {
        #expect(copiedSummaryPercent == 80)
        let readingText = "犍陀多は蜘蛛を助けたので糸を得た。"
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .summaryTrueFalse, text: "犍陀多は蜘蛛 を助る。", choices: summaryTrueFalseChoices, modelAnswer: summaryTrueFalseChoices[0], evidenceQuote: readingText),
                currentReadingText: readingText
            ) == .summaryCopiedFromReadingText
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .summaryTrueFalse, text: "犍陀多は蜘蛛を見る。", choices: summaryTrueFalseChoices, modelAnswer: summaryTrueFalseChoices[0], evidenceQuote: readingText),
                currentReadingText: readingText
            ) == nil
        )
        // 11 文字の 80% は 8.8 文字のため、8 文字の写しは残す (端数を切り捨てると捨ててしまう)
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .summaryTrueFalse, text: "犍陀多は蜘蛛を助ると。", choices: summaryTrueFalseChoices, modelAnswer: summaryTrueFalseChoices[0], evidenceQuote: readingText),
                currentReadingText: readingText
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .summaryTrueFalse, text: "犍陀多は蜘蛛を助る。", choices: summaryTrueFalseChoices, modelAnswer: summaryTrueFalseChoices[0], evidenceQuote: "御釈迦様は見ていた。"),
                currentReadingText: "御釈迦様は見ていた。",
                previousReadingText: readingText
            ) == .summaryCopiedFromReadingText
        )
    }

    /// 四択の正解の選択肢が、ほかのどの選択肢と比べても 2 倍以上かつ 5 字以上長ければ捨て、どちらかに 1 字足りなければ残す (両方の境界)。ほかの選択肢が無い時は目立つとしない。
    @Test func 四択の正解の選択肢だけが目立って長ければ捨てる() {
        #expect(standingOutCorrectChoiceLengthRatio == 2)
        #expect(standingOutCorrectChoiceLengthDifference == 5)
        // ほかの選択肢が 5 字: ちょうど 2 倍の 10 字は目立ち、9 字は比が足りない
        #expect(isCorrectChoiceStandingOut(choices: ["あいうえおかきくけこ", "さしすせそ", "たち", "な"], modelAnswer: "あいうえおかきくけこ"))
        #expect(!isCorrectChoiceStandingOut(choices: ["あいうえおかきくけ", "さしすせそ", "たち", "な"], modelAnswer: "あいうえおかきくけ"))
        // ほかの選択肢が 1 字: 差がちょうど 5 字の 6 字は目立ち、5 字は差が足りない
        #expect(isCorrectChoiceStandingOut(choices: ["あい うえおか", "犬", "猫", "鳥"], modelAnswer: "あい うえおか"))
        #expect(!isCorrectChoiceStandingOut(choices: ["あい うえお", "犬", "猫", "鳥"], modelAnswer: "あい うえお"))
        #expect(!isCorrectChoiceStandingOut(choices: ["あいうえおかきくけこ"], modelAnswer: "あいうえおかきくけこ"))
        let readingText = "犍陀多は悪事を重ねたから地獄に落ちた。"
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, text: "犍陀多はなぜ地獄に落ちたのか。", choices: ["悪事を重ねたから", "蜘蛛", "糸", "蓮"], modelAnswer: "悪事を重ねたから", evidenceQuote: readingText),
                currentReadingText: readingText
            ) == .correctChoiceStandsOut
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, text: "犍陀多はなぜ地獄に落ちたのか。", choices: ["悪事を重ね", "蜘蛛を", "糸を", "蓮を"], modelAnswer: "悪事を重ね", evidenceQuote: readingText),
                currentReadingText: readingText
            ) == nil
        )
    }

    /// 四択・記述・穴埋めで、2 字以上の模範の答えが問いの文 (穴埋めは空欄の外) にあれば捨て、1 字の模範の答えと、問いの文に無い模範の答えは残す (両側)。
    @Test func 模範の答えが問いの文にあれば捨てる() {
        let readingText = "犍陀多は蜘蛛を助けた。蜘蛛を助けた。"
        let evidenceQuote = "犍陀多は蜘蛛を助けた。"
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, text: "犍陀多は蜘蛛を助けたか。", modelAnswer: "蜘蛛を助けた", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == .modelAnswerInQuestionText
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, text: "犍陀多が助けたのは蜘蛛か。", choices: ["蜘蛛", "子犬", "子猫", "小鳥"], modelAnswer: "蜘蛛", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == .modelAnswerInQuestionText
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "犍陀多は蜘蛛を＿＿。蜘蛛を助けた。", modelAnswer: "助けた", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == .modelAnswerInQuestionText
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "犍陀多は蜘蛛を＿＿。", modelAnswer: "助けた", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, text: "犍陀多は何をしたか。", modelAnswer: "蜘蛛を助けた", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, text: "犍陀多が助けた虫は何か。", choices: ["虫", "犬", "猫", "鳥"], modelAnswer: "虫", evidenceQuote: evidenceQuote),
                currentReadingText: readingText
            ) == nil
        )
    }

    /// 穴埋めの模範の答えが「、」「，」で区切った句なら捨て、区切りの無い 1 語と、数の桁の半角の「,」は残す (両側)。
    @Test func 穴埋めの模範の答えが区切った句なら捨てる() {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "＿＿が好きだ。", modelAnswer: "妙な、凝った、ひねたもの", evidenceQuote: "妙な、凝った、ひねたものが好きだ。"),
                currentReadingText: "妙な、凝った、ひねたものが好きだ。"
            ) == .fillInTheBlankAnswerNotOneWord
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "＿＿を守る。", modelAnswer: "生物多様性，自然資本", evidenceQuote: "生物多様性，自然資本を守る。"),
                currentReadingText: "生物多様性，自然資本を守る。"
            ) == .fillInTheBlankAnswerNotOneWord
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "妙な、凝った、＿＿が好きだ。", modelAnswer: "骨董品", evidenceQuote: "妙な、凝った、骨董品が好きだ。"),
                currentReadingText: "妙な、凝った、骨董品が好きだ。"
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "＿＿冊を読んだ。", modelAnswer: "1,000", evidenceQuote: "1,000冊を読んだ。"),
                currentReadingText: "1,000冊を読んだ。"
            ) == .fillInTheBlankAnswerMinor
        )
    }

    /// 穴埋めの模範の答えが形容詞・動詞などの形なら捨てる。言葉は品質チェックで端末内のモデルが答えにしたもの (末尾の仮名の種類ごとに 1 つ以上)。
    @Test(arguments: ["面白い", "綺麗な", "髪の長い", "書いていられます", "救う", "書く", "泳ぐ", "存す", "打つ", "役に立たぬ", "遊ぶ", "読む", "現われる", " 明るい　"])
    func 穴埋めの模範の答えが活用する言葉の形なら捨てる(modelAnswer: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "それを＿＿と思う。", modelAnswer: modelAnswer, evidenceQuote: "それを\(modelAnswer)と思う。"),
                currentReadingText: "それを\(modelAnswer)と思う。"
            ) == .fillInTheBlankAnswerInflected
        )
    }

    /// 穴埋めの模範の答えが 1 文字・ひらがなだけ・算用数字を含む言葉・漢数字 (単位の字が 1 つ付くものを含む) なら捨てる。言葉は品質チェックで端末内のモデルが答えにしたものと、全角の数字。
    @Test(arguments: ["他", "鬼", "ひっくり", "てまえどり", "なかった", "3,500", "1.5℃", "Scope1", "５０", "二十五", "五拾", "三里", " 所　"])
    func 穴埋めの模範の答えが小さな言葉なら捨てる(modelAnswer: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "それを＿＿と思う。", modelAnswer: modelAnswer, evidenceQuote: "それを\(modelAnswer)と思う。"),
                currentReadingText: "それを\(modelAnswer)と思う。"
            ) == .fillInTheBlankAnswerMinor
        )
    }

    /// 穴埋めの模範の答えが、ほかの仮名で終わる言葉・漢字で終わる名詞・カタカナ・英字なら残す (上の検査と下の検査の反対側)。
    @Test(arguments: ["不仕合わせ", "助けた", "踊り", "爬虫類", "十字架", "三人称", "間の山節", "カメラ", "Daniel"])
    func 穴埋めの模範の答えが活用する言葉でも小さな言葉でもなければ残す(modelAnswer: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "それを＿＿と思う。", modelAnswer: modelAnswer, evidenceQuote: "それを\(modelAnswer)と思う。"),
                currentReadingText: "それを\(modelAnswer)と思う。"
            ) == nil
        )
    }
}
