import Foundation
import Testing

@testable import Doquiz

/// 端末内のモデルが返した問いの検査 (`questionRejectionReason`) が、出してはいけない問いだけを、当たった条件の理由で捨てることを確かめる。
@MainActor struct QuestionAcceptanceTests {
    /// 検査に渡す、今回の読書の本文。画面の行ごとに改行が入っている。
    private let currentReadingText = "吾輩は猫である。名前は\nまだ無い。"
    /// 検査に渡す、前の読書の本文。
    private let previousReadingText = "どこで生れたか頓と見当がつかぬ。"

    /// 保存しない問いを作る。
    private func makeQuestion(kind: QuestionKind, choices: [String], modelAnswer: String, evidenceQuote: String) -> Question {
        Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: kind,
            // 四択と記述は問いの形の検査 (`isQuestionSentence`) を通る疑問文にし、要約の正誤は疑問文にしない検査を通る平叙文にする
            text: kind == .summaryTrueFalse ? "問いの文" : "問いの文は何か。",
            choices: choices,
            modelAnswer: modelAnswer,
            evidenceQuote: evidenceQuote,
            readingSession: nil
        )
    }

    /// `question` を、テストの本文と `selectedQuestionKinds` で検査し、捨てた理由を返す (残る時は nil)。
    private func rejectionReason(question: Question, selectedQuestionKinds: [QuestionKind]) -> QuestionRejectionReason? {
        questionRejectionReason(
            question: question,
            selectedQuestionKinds: selectedQuestionKinds,
            currentReadingText: currentReadingText,
            previousReadingText: previousReadingText
        )
    }

    /// 選ばれた種類で、根拠の引用が本文にあり、選択式なら選択肢に模範の答えがある問いは、4 つの種類のどれも残る。
    @Test func 条件を満たす問いは残る() {
        #expect(
            rejectionReason(
                question: makeQuestion(
                    kind: .comprehension,
                    choices: ["犬", "猫", "人", "鳥"],
                    modelAnswer: "猫",
                    evidenceQuote: "吾輩は猫である。"
                ),
                selectedQuestionKinds: [.comprehension]
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(
                    kind: .summaryTrueFalse,
                    choices: ["正しい", "誤り"],
                    modelAnswer: "誤り",
                    evidenceQuote: "吾輩は猫である。"
                ),
                selectedQuestionKinds: [.summaryTrueFalse]
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeFillInTheBlankQuestion(text: "＿＿は猫である", modelAnswer: "吾輩"),
                selectedQuestionKinds: [.fillInTheBlank]
            ) == nil
        )
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: "吾輩は猫である。"),
                selectedQuestionKinds: [.written]
            ) == nil
        )
    }

    /// 同じ問いでも、種類が選ばれていなければ捨てられ、選ばれていれば残る。
    @Test func 選ばれていない種類の問いは捨てられる() {
        let question = makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: "吾輩は猫である。")
        #expect(rejectionReason(question: question, selectedQuestionKinds: [.comprehension, .summaryTrueFalse, .fillInTheBlank]) == .kindNotSelected)
        #expect(rejectionReason(question: question, selectedQuestionKinds: []) == .kindNotSelected)
        #expect(rejectionReason(question: question, selectedQuestionKinds: [.comprehension, .written]) == nil)
    }

    /// 根拠の引用が、渡した本文に無い文・本文と 1 文字違う文の時は、本文に無い理由で捨てられる。
    @Test(arguments: ["吾輩は犬である。", "本文に無い文"])
    func 根拠の引用が本文に無い問いは捨てられる(evidenceQuote: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == .evidenceQuoteNotInReadingText
        )
    }

    /// 根拠の引用が空・空白と改行だけの時は、空の理由で捨てられる。
    @Test(arguments: ["", " \n "])
    func 根拠の引用が空の問いは捨てられる(evidenceQuote: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == .evidenceQuoteEmpty
        )
    }

    /// 根拠の引用は、本文の改行をまたいでいても、引用の側に空白や改行が入っていても、前の読書の本文の一部でも、本文に含まれるとして残る。
    @Test(arguments: ["名前はまだ無い。", "名前は まだ無い。", "吾輩は猫である。\n名前は", "頓と見当がつかぬ。"])
    func 根拠の引用は空白と改行を除いて本文と比べる(evidenceQuote: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == nil
        )
    }

    /// 今回の本文の末尾と前の本文の先頭 (またはその逆) をつないだ文は、どちらの本文にも無いので捨てられる。
    @Test(arguments: ["まだ無い。どこで生れたか", "見当がつかぬ。吾輩は猫"])
    func 二つの本文にまたがる根拠の引用は捨てられる(evidenceQuote: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == .evidenceQuoteNotInReadingText
        )
    }

    /// 四択は、選択肢が互いに違う 4 つでなければ捨てられる (模範の答えと同じ誤りの選択肢がある、誤りの選択肢どうしが同じ、3 つしか無い、5 つある)。
    @Test(arguments: [
        ["猫", "猫", "犬", "鳥"],
        ["猫", "犬", "犬", "鳥"],
        ["猫", "犬", "鳥"],
        ["猫", "犬", "人", "鳥", "魚"],
    ])
    func 選択肢が互いに違う四つでない四択は捨てられる(choices: [String]) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, choices: choices, modelAnswer: "猫", evidenceQuote: "吾輩は猫である。"),
                selectedQuestionKinds: [.comprehension]
            ) == .choicesNotDistinct
        )
    }

    /// 四択と要約の正誤は、選択肢の中に模範の答えが無ければ捨てられる。選択肢が空の時も同じ。
    @Test(arguments: [
        (QuestionKind.comprehension, ["犬", "虎", "人", "鳥"], "猫"),
        (QuestionKind.comprehension, [String](), "猫"),
        (QuestionKind.summaryTrueFalse, ["正しい", "誤り"], "合っている"),
        (QuestionKind.summaryTrueFalse, [String](), "正しい"),
    ])
    func 選択肢に模範の答えが無い選択式の問いは捨てられる(kind: QuestionKind, choices: [String], modelAnswer: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: kind, choices: choices, modelAnswer: modelAnswer, evidenceQuote: "吾輩は猫である。"),
                selectedQuestionKinds: [kind]
            ) == .modelAnswerNotInChoices
        )
    }

    /// 本文の仮名だけの行を飛ばした引用は捨てられる。仮名だけの行を除いて比べると、本文に無い文が引用として残るため
    /// (ルビの行は文字認識の段 `recognizedLinesWithoutRubyLines` で除き、検査では除かない)。
    @Test func 本文の仮名だけの行を飛ばした引用は捨てられる() {
        #expect(
            questionRejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "灯台", evidenceQuote: "霧の濃い日は灯台に行く。"),
                selectedQuestionKinds: [.written],
                currentReadingText: "霧の濃い日は\nかならず\n灯台に行く。",
                previousReadingText: ""
            ) == .evidenceQuoteNotInReadingText
        )
    }

    /// 引用の全体が「」か『』で囲まれていても、囲みを除いて本文と同じなら残る (観測した値で再現)。
    @Test(arguments: ["「吾輩は猫である。」", "『吾輩は猫である。』", " 「吾輩は猫である。」\n"])
    func 括弧で囲んだ引用は囲みを除いて比べる(evidenceQuote: String) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == nil
        )
    }

    /// 囲みは引用の両端の 1 組だけを除く。片側だけの括弧・中身の言い換え・括弧だけの引用は捨てられる (境界)。
    @Test(arguments: [
        ("「吾輩は猫である。", QuestionRejectionReason.evidenceQuoteNotInReadingText),
        ("「吾輩は犬である。」", QuestionRejectionReason.evidenceQuoteNotInReadingText),
        ("「吾輩は猫である。』", QuestionRejectionReason.evidenceQuoteNotInReadingText),
        ("「」", QuestionRejectionReason.evidenceQuoteEmpty),
    ])
    func 囲みを除いても本文に無い引用は捨てられる(evidenceQuote: String, rejectionReason: QuestionRejectionReason) {
        #expect(
            self.rejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: evidenceQuote),
                selectedQuestionKinds: [.written]
            ) == rejectionReason
        )
    }

    /// 本文自体が「」を含む時は、囲みを含めた引用もそのまま本文と比べて残る。
    @Test func 本文の括弧を含む引用は残る() {
        #expect(
            questionRejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "猫", evidenceQuote: "「吾輩は猫である。」"),
                selectedQuestionKinds: [.written],
                currentReadingText: "彼は「吾輩は猫である。」と言った。",
                previousReadingText: ""
            ) == nil
        )
    }

    /// 本文の言葉を言い換えた引用 (画像の入力で観測した「日誌」を「日記」にした引用) は、囲みを除いても捨てられる。
    @Test func 言い換えた引用は捨てられる() {
        #expect(
            questionRejectionReason(
                question: makeQuestion(kind: .written, choices: [], modelAnswer: "日誌", evidenceQuote: "「その日の霧の濃さを日記に書きとめる。」"),
                selectedQuestionKinds: [.written],
                currentReadingText: "拭き終えると、窓から沖を眺めて、\nその日の霧の濃さを日誌に書きとめ\nる。",
                previousReadingText: ""
            ) == .evidenceQuoteNotInReadingText
        )
    }

    /// 本文 `currentReadingText` に根拠のある、問いの文が `text` の要約の正誤の問いを返す。
    private func makeSummaryQuestion(text: String, modelAnswer: String = "正しい") -> Question {
        Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: .summaryTrueFalse,
            text: text,
            choices: summaryTrueFalseChoices,
            modelAnswer: modelAnswer,
            evidenceQuote: "吾輩は猫である。",
            readingSession: nil
        )
    }

    /// 要約の正誤の問いの文が疑問文なら捨てられる。1 つ目は owner が 2026-12-02 に実機で観測した問いの文 (issue #146)。
    @Test(arguments: [
        "本文から読み取れる主人公の年齢と結婚状況について書かれた文は何ですか？",
        "吾輩の名前は何?",
        "吾輩は猫ですか。",
        "吾輩には名前がありますか",
        "吾輩は猫でしょうか",
        "吾輩は猫だろうか。",
        "なぜ吾輩には名前が無いのか",
        "吾輩は猫ですか？ \n",
        // 2026-12-02 に main の品質チェックで、要約の正誤として検査を通った「か。」で終わる質問文 (issue #146)
        "潮見町の灯台はどこに立っているか。",
        "霧の濃い日に灯りを使用すると、船に届かない場合があるか。",
        // 文の全体を括弧で囲んだ疑問文 (PR #154 のレビューで指摘された形)
        "「本文から読み取れる主人公の年齢について書かれた文は何ですか？」",
        "『吾輩は猫ですか。』",
        "（吾輩の名前は何か）",
        // 「らか」で終わるが疑問の言葉に「から」「いくら」が付いた問い (PR #154 のレビューで指摘された形)
        "霧笛が聞こえるのはどこからか。",
        "灯台が使われ始めたのはいつからか",
        "この灯りの値段はいくらか。",
        // 「らいか」で終わり「らか」の除外に当たらない疑問文 (「らか」の除外が広がった時に気づくため)
        "灯台の高さはどれくらいか。",
        // 「か」で終わる形容の言葉 (のどか・大まか等) に、問いの「か」が続いた疑問文 (形容の言葉の除外が問いまで広がった時に気づくため。issue #164)
        "岬の村はのどかか。",
        "本文の説明は大まかか",
        "灯台守の体つきはふくよかか。",
        "地図の線はおおまかか",
        "見張りは疎かか。",
        "見張りはおろそかか",
        "その考えはあさはかか。",
    ])
    func 疑問文の要約の正誤は捨てられる(text: String) {
        #expect(
            rejectionReason(question: makeSummaryQuestion(text: text), selectedQuestionKinds: [.summaryTrueFalse])
                == .summaryIsInterrogative
        )
    }

    /// 要約の正誤の問いの文が平叙文なら、「か」を含む文・「か」で終わる文 (「かどうか」「どちらか」「いずれか」・「明らか」「穏やか」のような形容の言葉) でも残る (疑問文の境界)。
    @Test(arguments: [
        "吾輩は猫であり、名前はまだ無い。",
        "吾輩は名前があるかどうか分からない",
        "吾輩は名前を付けるかどうか",
        "吾輩は猫か犬のどちらか。",
        "吾輩の名は猫か犬のいずれか",
        "吾輩は名前があるかないかを気にしない。",
        "灯台のまわりの海は穏やか。",
        "霧の日に灯りが届かないことは明らか",
        "夜の岬は静か。",
        "灯りは遥か",
        "式は厳か。",
        "部屋は暖か。",
        "建てられた年は定か",
        "夜の岬はしずか。",
        "吾輩は確かに猫である。",
        // 「らか」「やか」以外の「か」で終わる形容の言葉 (issue #164 の夜間のマージ後レビューで、疑問文として捨てられると指摘された形と、同じ形の言葉)
        "岬の村はのどか。",
        "本文の説明は大まか。",
        "地図の線はおおまか",
        "灯台守の体つきはふくよか。",
        "見張りは疎か。",
        "見張りはおろそか",
        "その考えはあさはか。",
    ])
    func 平叙文の要約の正誤は残る(text: String) {
        #expect(!isInterrogativeSentence(text: text))
        #expect(rejectionReason(question: makeSummaryQuestion(text: text), selectedQuestionKinds: [.summaryTrueFalse]) == nil)
    }

    /// 要約の正誤の問いの文が、答えを書くよう頼む文なら捨てられる。1 つ目は owner が 2026-12-12 に実機で観測した問いの文 (issue https://github.com/bannzai/doquiz/issues/185 )。
    /// 2 つ目から、頼む文末 (`summaryAnswerRequestEndings`) の 1 つずつと、文の全体を「」『』で囲んだ形・前後に空白のある形・感嘆符で終わる形。
    /// 括弧で囲まずに頼む言葉で終わる文 (「…、よく考えなさい。」) は、頼む文と形で見分けられないため捨てる側に置く (`documents/DIRECTION.md` の「決めたこと」の 2026-12-13 の行)。
    /// 「休みなさい」は、捨てない挨拶の言葉「おやすみなさい」と同じ字で終わるが、挨拶の言葉ではないため捨てられる。
    @Test(arguments: [
        "本文の内容から、オフの状態をつくるための具体的な方法をすべて挙げてください。",
        "灯台守が毎朝することを説明しなさい。",
        "霧笛を鳴らす間隔を書いて下さい",
        "霧笛を鳴らす理由を説明せよ。",
        "灯台守の仕事を答えよ。",
        "灯台守の仕事を三つ挙げよ。",
        "三枝が霧笛を鳴らした理由を述べよ。",
        "霧笛の間隔を書け。",
        "灯台の位置を示せ。",
        "霧笛の間隔を答えろ。",
        "三枝が霧笛を鳴らした理由を述べろ。",
        "灯台守の仕事を挙げろ。",
        "灯台守の仕事の要点を、よく考えなさい。",
        "灯台で今夜はゆっくり休みなさい。",
        "「霧笛を鳴らす理由を書いてください。」",
        "『灯台守の仕事を説明しなさい』",
        " 霧笛を鳴らす理由を書いてください。 \n",
        "霧笛を鳴らす理由を書いてください！",
        "灯台守の仕事を説明しなさい!",
        "「「蜘蛛の糸」の御釈迦様の口癖を書いてください。」",
    ])
    func 答えを書くよう頼む文の要約の正誤は捨てられる(text: String) {
        #expect(isAnswerRequestSentence(text: text))
        #expect(rejectionReason(question: makeSummaryQuestion(text: text), selectedQuestionKinds: [.summaryTrueFalse]) == .summaryIsAnswerRequest)
    }

    /// 要約の正誤の問いの文が、頼む文末に近いが正しいか誤りかを判断できる平叙文なら残る (頼む文の境界)。
    /// 「でしょう」で終わる推量の文と、1 字の「べ」で終わる体言止め (`summaryAnswerRequestEndings` から除いた 2 つ)、
    /// 頼む言葉を括弧で引いて終わる文・文の途中に引く文、「なさい」で終わる挨拶の言葉 (おやすみなさい・ごめんなさい・おかえりなさい と、漢字で書いた お休みなさい・御免なさい・お帰りなさい) で終わる文、
    /// issue 185 の完了条件に書かれた平叙文の要約。
    @Test(arguments: [
        "主人公は町を出たのでしょう。",
        "灯台で過ごす静かな夕べ。",
        "先生の口癖は「よく考えなさい」。",
        "「蜘蛛の糸」の御釈迦様の口癖は「よく考えなさい」。",
        "三枝は「来てください」と頼まれて岬へ向かった。",
        "母が最後にかけた言葉はおやすみなさい。",
        "三枝は灯台守に何度もごめんなさい。",
        "帰った三枝を迎えたのは祖母のおかえりなさい。",
        "母が最後にかけた言葉はお休みなさい。",
        "三枝は灯台守に何度も御免なさい。",
        "帰った三枝を迎えたのは祖母のお帰りなさい。",
        "科学者は、論理の連鎖の輪を失わないために正確で緻密な頭脳を必要とする。",
    ])
    func 頼む文末に近い平叙文の要約の正誤は残る(text: String) {
        #expect(!isAnswerRequestSentence(text: text))
        #expect(rejectionReason(question: makeSummaryQuestion(text: text), selectedQuestionKinds: [.summaryTrueFalse]) == nil)
    }

    /// 四択と記述では、答えを書くよう頼む文は今までどおり問いの形として残る (要約の正誤だけで捨てる)。
    @Test(arguments: [QuestionKind.comprehension, .written])
    func 答えを書くよう頼む文は四択と記述では残る(kind: QuestionKind) {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: kind, text: "本文の内容から、オフの状態をつくるための具体的な方法をすべて挙げてください。"),
                selectedQuestionKinds: [kind]
            ) == nil
        )
    }

    /// 問いの文か模範の答えが空 (空白と改行だけ) なら、どの種類でも捨てられる。
    @Test(arguments: [
        (QuestionKind.written, "", "猫"),
        (QuestionKind.fillInTheBlank, " \n", "猫"),
        (QuestionKind.written, "吾輩は何か", ""),
        (QuestionKind.fillInTheBlank, "吾輩は＿＿である", "　"),
    ])
    func 問いの文か模範の答えが空の問いは捨てられる(kind: QuestionKind, text: String, modelAnswer: String) {
        #expect(
            rejectionReason(
                question: Question(
                    id: UUID(),
                    createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
                    kind: kind,
                    text: text,
                    choices: [],
                    modelAnswer: modelAnswer,
                    evidenceQuote: "吾輩は猫である。",
                    readingSession: nil
                ),
                selectedQuestionKinds: [kind]
            ) == .questionTextOrModelAnswerEmpty
        )
    }

    /// 四択の選択肢と模範の答えが空の時も、選択肢に模範の答えがあっても捨てられる。
    @Test func 模範の答えが空の四択は捨てられる() {
        #expect(
            rejectionReason(
                question: makeQuestion(kind: .comprehension, choices: ["", "犬", "人", "鳥"], modelAnswer: "", evidenceQuote: "吾輩は猫である。"),
                selectedQuestionKinds: [.comprehension]
            ) == .questionTextOrModelAnswerEmpty
        )
    }

    /// 本文 `currentReadingText` に根拠のある、問いの文が `text` で模範の答えが `modelAnswer` の穴埋めの問いを返す。
    private func makeFillInTheBlankQuestion(text: String, modelAnswer: String) -> Question {
        Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: .fillInTheBlank,
            text: text,
            choices: [],
            modelAnswer: modelAnswer,
            evidenceQuote: "吾輩は猫である。",
            readingSession: nil
        )
    }

    /// 穴埋めの問いの文の空欄が 1 つでなければ捨てられる。空欄の無い 2 つは 2026-12-02 に main の品質チェックで検査を通った問いの形 (issue #146)。
    @Test(arguments: [
        ("霧の濃い日に灯りが届かない理由は何か。", "灯りだけでは船に届かない"),
        ("吾輩は猫である", "猫"),
        ("＿＿は＿＿である", "猫"),
        ("吾輩は＿＿である。名前は__無い", "猫"),
        ("吾輩は猫である。名前は_まだ無い", "無い"),
    ])
    func 空欄が1つでない穴埋めは捨てられる(text: String, modelAnswer: String) {
        #expect(
            rejectionReason(question: makeFillInTheBlankQuestion(text: text, modelAnswer: modelAnswer), selectedQuestionKinds: [.fillInTheBlank])
                == .fillInTheBlankBlankCountNotOne
        )
    }

    /// 空欄が 1 つで、埋め戻した文が本文にあれば残る。空欄の長さ・半角の「_」・両端の「」・空白・改行・前の本文の文でも残る (空欄の数と埋め戻しの境界)。
    @Test(arguments: [
        ("＿＿は猫である", "吾輩"),
        ("＿＿＿＿は猫である。", "吾輩"),
        ("___は猫である", "吾輩"),
        ("「＿＿は猫である。」", "吾輩"),
        ("＿＿は まだ無い。", "名前"),
        ("どこで生れたか頓と＿＿がつかぬ。", "見当"),
    ])
    func 空欄が1つで埋め戻した文が本文にある穴埋めは残る(text: String, modelAnswer: String) {
        #expect(
            rejectionReason(question: makeFillInTheBlankQuestion(text: text, modelAnswer: modelAnswer), selectedQuestionKinds: [.fillInTheBlank]) == nil
        )
    }

    /// 空欄を模範の答えで埋めた文が本文に無ければ捨てられる。1 つ目は 2026-12-02 に main の品質チェックで検査を通った問いの形
    /// (本文は「三十秒おきに」で、埋め戻すと本文に無い文になる。issue #146)。
    @Test(arguments: [
        ("吾輩は＿＿に鳴らした", "三十秒"),
        ("吾輩は＿＿である", "犬"),
        ("吾輩は＿＿", "猫である。名前はまだ無い。どこで"),
    ])
    func 埋め戻した文が本文に無い穴埋めは捨てられる(text: String, modelAnswer: String) {
        #expect(
            rejectionReason(question: makeFillInTheBlankQuestion(text: text, modelAnswer: modelAnswer), selectedQuestionKinds: [.fillInTheBlank])
                == .fillInTheBlankFilledTextNotInReadingText
        )
    }

    /// 穴埋めの空欄が文の全部か複数の文になっている問いは捨てられる (PR #154 のレビューで指摘された形)。
    @Test(arguments: [
        ("＿＿。", "吾輩は猫である"),
        ("「＿＿」", "吾輩は猫である。"),
        ("吾輩は＿＿", "猫である。名前は"),
        ("吾輩は＿＿無い。", "猫である。名前はまだ"),
    ])
    func 空欄が言葉1つでない穴埋めは捨てられる(text: String, modelAnswer: String) {
        #expect(
            rejectionReason(question: makeFillInTheBlankQuestion(text: text, modelAnswer: modelAnswer), selectedQuestionKinds: [.fillInTheBlank])
                == .fillInTheBlankAnswerNotOneWord
        )
    }

    /// 本文に半角の「_」が 1 字ある文の穴埋めは、その「_」を空欄と数えず残る (空欄の数の境界)。
    @Test func 本文の半角の下線1字は空欄と数えない() {
        #expect(
            questionRejectionReason(
                question: makeFillInTheBlankQuestion(text: "変数名は snake_case の＿＿で書く", modelAnswer: "形式"),
                selectedQuestionKinds: [.fillInTheBlank],
                currentReadingText: "吾輩は猫である。変数名は snake_case の形式で書く",
                previousReadingText: ""
            ) == nil
        )
    }

    /// issue https://github.com/bannzai/doquiz/issues/182 の画像 (owner が 2026-12-10 に実機で見た記述の問い) の問いの文。issue 183 が「回りくどい」とした形。
    private let ownerReportedVerboseQuestionText =
        "ブリューマ・ツァイガルニクによって提唱された「ツァイガルニク効果」とは何か。この効果の実験では、被験者たちがパズルや計算問題、の組み立てや泥人形の作製といった複数の作業を、次の２つのグループに分けて行わせました。① それぞれの作業を最後まで完了してから次の作業へと移行することを繰り返し たグループ ② それぞれの作業を途中で中断してから次の作業へ移行することを繰り返したグループ そして、すべての作業が終わったタイミングで、被験者たちに「いまやった作業にはどのようなものがあったか」と質問しました。"

    /// 問いの文が `text` で、本文 `currentReadingText` に根拠のある、種類 `kind` の問いを返す。
    private func makeQuestion(kind: QuestionKind, text: String) -> Question {
        Question(
            id: UUID(),
            createdDateTime: Date(timeIntervalSince1970: 1_800_000_000),
            kind: kind,
            text: text,
            choices: kind == .comprehension ? ["猫", "犬", "人", "鳥"] : kind == .summaryTrueFalse ? summaryTrueFalseChoices : [],
            modelAnswer: kind == .comprehension ? "猫" : kind == .summaryTrueFalse ? "正しい" : kind == .fillInTheBlank ? "吾輩" : "猫",
            evidenceQuote: "吾輩は猫である。",
            readingSession: nil
        )
    }

    /// owner の画像の問いの文は、記述・四択・要約の正誤で回りくどいとして捨てられる。
    @Test(arguments: [QuestionKind.written, .comprehension, .summaryTrueFalse])
    func ownerの画像の問いの文は回りくどいとして捨てられる(kind: QuestionKind) {
        #expect(isVerboseQuestionText(text: ownerReportedVerboseQuestionText))
        #expect(questionTextSentenceCount(text: ownerReportedVerboseQuestionText) == 3)
        #expect(rejectionReason(question: makeQuestion(kind: kind, text: ownerReportedVerboseQuestionText), selectedQuestionKinds: [kind]) == .questionTextVerbose)
    }

    /// 問いかけ 1 文の短い問いの文と、2 文までで 80 文字までの要約の文は通る。
    @Test(arguments: [
        (QuestionKind.written, "「ツァイガルニク効果」とは何か。"),
        (.comprehension, "吾輩の名前について、本文は何と書いているか。"),
        (.summaryTrueFalse, "吾輩は名前を持たない。種類は猫だ。"),
        (.written, "犍陀多が「しめた。しめた。」と笑ったのはなぜか。"),
    ])
    func 短い問いの文は通る(kind: QuestionKind, text: String) {
        #expect(!isVerboseQuestionText(text: text))
        #expect(rejectionReason(question: makeQuestion(kind: kind, text: text), selectedQuestionKinds: [kind]) == nil)
    }

    /// 穴埋めは本文の 1 文を写す形のため、長い文でも回りくどいとしない (空欄が 1 つなら通る)。
    @Test func 穴埋めは長い文でも通る() {
        let repeatedText = String(repeating: "名前はまだ無い。", count: 12)
        #expect(isVerboseQuestionText(text: "＿＿は猫である。" + repeatedText))
        #expect(
            questionRejectionReason(
                question: makeQuestion(kind: .fillInTheBlank, text: "＿＿は猫である。" + repeatedText),
                selectedQuestionKinds: [.fillInTheBlank],
                currentReadingText: "吾輩は猫である。" + repeatedText,
                previousReadingText: previousReadingText
            ) == nil
        )
    }

    /// 文の数は、文末の記号と改行で区切って数え、括弧の中の文末の記号では区切らない。境界は 2 文で通り 3 文で捨てる。
    @Test(arguments: [
        ("何か。", 1),
        ("何か？", 1),
        ("犍陀多は「しめた。しめた。」と笑った。", 1),
        ("一。二。", 2),
        ("一。二。三。", 3),
        ("一\n二\n三", 3),
        ("① 一 ② 二", 1),
        // 英語の問いの文は、空白か文の終わりが続く「.」でも区切り、小数点では区切らない (PR https://github.com/bannzai/doquiz/pull/184 の Codex のレビューで指摘された)
        ("Why did he leave? He was tired. He needed rest.", 3),
        ("Why did the price rise 3.5 percent?", 1),
        ("He left. Why?", 2),
        // 敬称と略語の「.」では区切らない (PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで指摘された)
        ("What did Dr. Jekyll tell Mr. Utterson?", 1),
        ("What distinguishes the U.S. from the U.K. in this passage?", 1),
        ("He moved to the U.S. Why? What changed?", 2),
        ("Name a tool, e.g. a hammer. Why is it useful? How is it used?", 3),
        // 空白で区切った名前のイニシャル (大文字 1 字と「.」の後に空白と大文字が続く形) の「.」では区切らない (夜間のマージ後レビューで指摘された。issue https://github.com/bannzai/doquiz/issues/192 )。
        // 大文字 1 字で終わる文の後に大文字で始まる文が続く形 (「plan B. Why?」) も 1 文と数える (問いを捨てない側に倒す。区切りは「?」で数える)
        ("What did P. Q. Writer write?", 1),
        ("Who is Agent R. R. Code?", 1),
        ("Why did they choose plan B. Why not plan A?", 1),
        ("Who wrote it? P. Q. Writer did. Why?", 3),
        // 大文字 1 字の「.」の後に大文字でない文字が続く時は、今までどおり区切る
        ("He chose plan B. then he left. Why?", 3),
        ("He chose plan B. 2 days passed. Why?", 3),
        ("Is the answer B? Why? What changed?", 3),
        // イニシャルとして区切らないのは大文字 1 字の語だけで、大文字で終わる 2 字以上の語 (略称) の「.」では今までどおり区切る (夜間のマージ後レビューで指摘された。issue https://github.com/bannzai/doquiz/issues/259 )
        ("He works at NASA. Why? What changed?", 3),
    ])
    func 文の数は括弧の中では区切らない(text: String, sentenceCount: Int) {
        #expect(questionTextSentenceCount(text: text) == sentenceCount)
    }

    /// 文字の数は、80 文字 (空白を除く) までなら回りくどいとせず、81 文字で回りくどいとする。
    @Test func 文字の数は80文字までなら通る() {
        #expect(!isVerboseQuestionText(text: String(repeating: "あ", count: 80)))
        #expect(!isVerboseQuestionText(text: String(repeating: "あ", count: 80) + " \n"))
        #expect(isVerboseQuestionText(text: String(repeating: "あ", count: 81)))
        #expect(isVerboseQuestionText(text: "一。二。三。"))
    }

    /// 「…はどちらか」「…はいずれか」で終わる文は選ぶものを聞く問いの形で、記述の問いとして残り、要約の正誤からは疑問文として捨てられる
    /// (PR https://github.com/bannzai/doquiz/pull/184 のレビューで、「主人公が向かった先はどちらか。」が捨てられると指摘された)。
    /// 「猫か犬のどちらか。」のように「の」が前に付く形は平叙文のまま (上の `平叙文の要約の正誤は残る`)。
    @Test(arguments: ["主人公が向かった先はどちらか。", "次のうち正しいのはいずれか"])
    func 選ぶものを聞く文は問いの形(text: String) {
        #expect(isInterrogativeSentence(text: text))
        #expect(rejectionReason(question: makeQuestion(kind: .written, text: text), selectedQuestionKinds: [.written]) == nil)
        #expect(rejectionReason(question: makeSummaryQuestion(text: text), selectedQuestionKinds: [.summaryTrueFalse]) == .summaryIsInterrogative)
    }

    /// 英語の本から作った問いの文は、文字の数と問いの形の文末で捨てず、文の数だけで回りくどいかを見る。
    /// 1 つ目は 16 語で空白を除いて 84 文字の 1 文 (PR https://github.com/bannzai/doquiz/pull/184 のレビューで、日本語の 80 文字の基準で捨てられると指摘された)。
    @Test(arguments: [
        (QuestionKind.written, "What does the author say about the relationship between learning and social status in this passage?"),
        (.written, "Explain why the narrator stopped reading."),
        (.comprehension, "Which word describes the narrator best?"),
    ])
    func 英語の問いの文は文字の数と日本語の文末で捨てない(kind: QuestionKind, text: String) {
        #expect(!isVerboseQuestionText(text: text))
        #expect(rejectionReason(question: makeQuestion(kind: kind, text: text), selectedQuestionKinds: [kind]) == nil)
    }

    /// 英語の問いの文でも、文が 3 つ以上あれば回りくどいとして捨て、仮名を含む 81 文字の問いの文は今までどおり捨てる。
    @Test func 英語の問いの文も文が3つ以上なら捨てられる() {
        let text = "Why did he stop? What did he see? How did he feel?"
        #expect(isVerboseQuestionText(text: text))
        #expect(rejectionReason(question: makeQuestion(kind: .written, text: text), selectedQuestionKinds: [.written]) == .questionTextVerbose)
        #expect(isVerboseQuestionText(text: "Why " + String(repeating: "あ", count: 78)))
    }

    /// 仮名を含む問いの文だけを日本語の問いの文と見なす (漢字だけ・英字だけの文は含まない)。
    @Test(arguments: [("何か。", true), ("カタカナ", true), ("漢字", false), ("What is it?", false), ("", false)])
    func 仮名を含むかを見分ける(text: String, containsKanaText: Bool) {
        #expect(containsKana(text: text) == containsKanaText)
    }

    /// 疑問文と、答えを求める文末 (「なさい」「ください」「下さい」「せよ」「えよ」「げよ」「べ」「でしょう」) の文は問いの形とし、本文を写した平叙文は問いの形としない。
    /// 平叙文の側は、品質チェックで端末内のモデルが四択と記述の問いの文に返した文 (2026-12-10 の run3)。
    @Test(arguments: [
        ("極楽はどの時間帯だったか。", true),
        ("犍陀多が笑ったのはなぜですか？", true),
        ("霧笛を鳴らした理由を説明しなさい。", true),
        ("この場面で起きたことを書いてください", true),
        ("地理学とは何かを述べよ。", true),
        ("学問の大切さを本文に沿って答えよ。", true),
        ("正しいものを選べ。", true),
        ("場面を説明して下さい。", true),
        ("理由を挙げよ。", true),
        ("この場面で起きたことは何でしょう。", true),
        ("理由を書け。", true),
        ("要点を示せ。", true),
        ("理由を答えろ。", true),
        ("罪人は蜘蛛の糸を細く光っている糸で登る。", false),
        ("日本の政風は、外は万国の公法をもって外国に交わり、内は人民に自由独立の趣旨を示した。", false),
        // 「か」で終わる問いは、要約の正誤で平叙文と見なす形容の言葉の文末 (「かすか」「確か」「定か」「らか」「どちらか」) に当たっても問いの形とする
        // (PR https://github.com/bannzai/doquiz/pull/184 の代わりのレビューで、本物の問いが捨てられると指摘された)。「かどうか」で終わる文は問いの形としない
        ("筆者は学んだことを仕事にどう生かすか。", true),
        ("この記述は正確か。", true),
        ("これは誰の決定か。", true),
        ("犯人は彼らか。", true),
        ("登ったのは糸と梯子のどちらか。", true),
        ("正しいかどうか。", false),
        ("問いを並べ替えた。", false),
        // 足した文末に似ているが答えを求めない文 (「下さい」を含むが文末でない・「げ」で終わる・「でしょ」で止まる)
        ("下さいと言った。", false),
        ("彼は顔を上げ。", false),
        ("雨でしょ。", false),
        ("手紙が書けた。", false),
        ("答えを示せない。", false),
        // 「か」も「？」も付けず疑問の言葉で終わる問い (`questionWordEndings`。夜間のマージ後レビューで、四択の普通の問いが捨てられると指摘された。
        // issue https://github.com/bannzai/doquiz/issues/192 )。疑問の言葉を文の途中に含むだけの平叙文は問いの形としない
        ("この文章の内容と合うものはどれ。", true),
        ("登ったのは糸と梯子のどちら。", true),
        ("犍陀多が地獄に落ちたのはなぜ。", true),
        ("蜘蛛を助けたのは誰。", true),
        ("蜘蛛を助けたのはだれ", true),
        ("御釈迦様が池のふちに立っていたのはいつ。", true),
        ("犍陀多が登ったものは何。", true),
        ("犍陀多が登ったものはなに。", true),
        ("犍陀多が地獄に落ちたのは何故。", true),
        // 同じ字で終わる言葉の平叙文も問いの形と見なす (問いを捨てない側に倒す。documents/DIRECTION.md の 2026-12-18 の行)
        ("山の斜面で起きたのはなだれ。", true),
        ("罪人がいた場所はどこ。", true),
        ("その後の犍陀多の様子はどう。", true),
        ("蓮の花はいくつ。", true),
        ("糸の値段はいくら。", true),
        ("どれも同じだった。", false),
        ("何も無い。", false),
        ("なぜか笑った。", false),
        ("誰もいない。", false),
        ("いつも通り。", false),
        ("どこにもない。", false),
        ("どうしても登れなかった。", false),
        ("どちらでもよかった。", false),
        ("なにもない。", false),
        ("何故か笑った。", false),
        ("だれもいない。", false),
        ("いくつもあった。", false),
        ("いくらでもある。", false),
    ])
    func 問いの形は疑問文か答えを求める文末で見分ける(text: String, isQuestion: Bool) {
        #expect(isQuestionSentence(text: text) == isQuestion)
    }

    /// 四択と記述で問いの形でない問いの文は捨て、要約の正誤と穴埋めの平叙文は問いの形の検査で捨てない。
    @Test func 四択と記述で問いの形でない文は捨てられる() {
        for kind in [QuestionKind.comprehension, .written] {
            #expect(rejectionReason(question: makeQuestion(kind: kind, text: "罪人は蜘蛛の糸を細く光っている糸で登る。"), selectedQuestionKinds: [kind]) == .questionTextNotQuestion)
            #expect(rejectionReason(question: makeQuestion(kind: kind, text: "罪人は何を登ったか。"), selectedQuestionKinds: [kind]) == nil)
        }
        #expect(rejectionReason(question: makeQuestion(kind: .summaryTrueFalse, text: "罪人は蜘蛛の糸を登った。"), selectedQuestionKinds: [.summaryTrueFalse]) == nil)
        #expect(rejectionReason(question: makeFillInTheBlankQuestion(text: "＿＿は猫である", modelAnswer: "吾輩"), selectedQuestionKinds: [.fillInTheBlank]) == nil)
    }

    /// 疑問の言葉で終わる四択の問いと、空白で区切ったイニシャルを含む英語の 1 文の問いは捨てない (issue https://github.com/bannzai/doquiz/issues/192 の再現の入力)。
    @Test func 疑問の言葉で終わる問いとイニシャルを含む英語の問いは捨てない() {
        #expect(rejectionReason(question: makeQuestion(kind: .comprehension, text: "この文章の内容と合うものはどれ。"), selectedQuestionKinds: [.comprehension]) == nil)
        #expect(rejectionReason(question: makeQuestion(kind: .written, text: "What did P. Q. Writer write?"), selectedQuestionKinds: [.written]) == nil)
    }

    /// 疑問の言葉の文末 (`questionWordEndings`) は四択・記述の問いの形の判定だけに使い、要約の正誤の疑問文の判定には使わない
    /// (「…はなだれ。」「…はいくら。」のような正しいか誤りかを判断できる平叙文を、疑問文として捨てないため)。
    @Test func 疑問の言葉の文末は要約の正誤の疑問文の判定に使わない() {
        for text in ["山の斜面で起きたのはなだれ。", "店で買ったのはいくら。"] {
            #expect(!isInterrogativeSentence(text: text), "\(text)")
            #expect(rejectionReason(question: makeQuestion(kind: .summaryTrueFalse, text: text), selectedQuestionKinds: [.summaryTrueFalse]) == nil, "\(text)")
        }
    }

    /// 穴埋めでない問いの文に空欄「＿＿」があれば捨て、穴埋めの空欄は捨てない (品質チェックで端末内のモデルが返した問いの文で確かめる)。
    @Test func 穴埋めでない問いの文に空欄があれば捨てられる() {
        for kind in [QuestionKind.comprehension, .written] {
            #expect(rejectionReason(question: makeQuestion(kind: kind, text: "なぜ大森教授は私に、＿＿について失礼な事を云ったのか。"), selectedQuestionKinds: [kind]) == .questionTextHasBlankOutsideFillInTheBlank)
        }
        #expect(rejectionReason(question: makeQuestion(kind: .summaryTrueFalse, text: "頭のいい学者は＿＿という理由で仕事をやめることが多い。"), selectedQuestionKinds: [.summaryTrueFalse]) == .questionTextHasBlankOutsideFillInTheBlank)
        #expect(rejectionReason(question: makeFillInTheBlankQuestion(text: "＿＿は猫である", modelAnswer: "吾輩"), selectedQuestionKinds: [.fillInTheBlank]) == nil)
    }

    /// 穴埋めでない問いの文の半角の「__」は空欄と見なさない (プログラミングの本の識別子を含む問いを捨てないため。PR https://github.com/bannzai/doquiz/pull/184 のレビューで指摘された)。
    @Test func 穴埋めでない問いの文の半角の下線は空欄と見なさない() {
        #expect(rejectionReason(question: makeQuestion(kind: .written, text: "What does the __init__ method do?"), selectedQuestionKinds: [.written]) == nil)
    }
}
