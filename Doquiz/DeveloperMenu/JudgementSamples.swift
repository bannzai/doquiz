#if DEBUG
    import Foundation

    /// 答えの判定を確かめる見本の、問いの文の長さ。
    nonisolated enum JudgementSampleQuestionLength: String, CaseIterable, Codable {
        /// 問いかけの 1 文だけの問いの文
        case short
        /// 問いかけの後ろか前に、本文を写した文が数文続く問いの文 (owner が実機で見た問いの形。issue https://github.com/bannzai/doquiz/issues/182 の画像)。
        /// 穴埋めでは、本文を写した長い 1 文の問いの文も含む (`gakumon-fill-long`。穴埋めは本文の文を写す形のため)
        case long
    }

    /// 答えの判定を確かめる見本の、利用者の答えが模範の答えとどう違うかの場合。
    ///
    /// 場合の一覧は issue https://github.com/bannzai/doquiz/issues/182 の完了条件の「判定の見本」による。
    nonisolated enum JudgementSampleAnswerCase: String, CaseIterable, Codable {
        /// 模範の答えと逆の意味か、否定した答え
        case opposite
        /// 模範の答えの要点の一部だけが合っている答え
        case partial
        /// 言い回しや表記は違うが、模範の答えと同じ意味の答え
        case paraphrase
        /// 問いと関係の無い答え
        case unrelated
        /// 空か、意味の無い文字の並び
        case meaningless
        /// 問いの文をそのまま写した答え
        case copiedQuestion

        /// この場合の答えを、合っていると判定するのが期待どおりか。
        ///
        /// 同じ意味の言い換えだけを合っているとする。一部だけ合っている答えも合っていないとするのが期待どおりで
        /// (記述の模範の答えは要点を全部述べた文で、要点の一部だけで「合っていそうです」と出すと、残りの要点を読み落としたことに気づけないため)、
        /// 配る指示の文ではこれを求めずに回数を比べ続ける (`documents/DIRECTION.md` の「決めたこと」の 2026-12-10 の行)。
        var expectsCorrect: Bool {
            self == .paraphrase
        }
    }

    /// 答えの判定を確かめる見本の問い 1 つと、それへの利用者の答え。
    nonisolated struct JudgementSampleQuestion {
        /// 見本の問いを見分ける名前。報告に出す。
        let id: String
        /// 問いの種類。判定するのは穴埋めと記述だけ (四択と要約の正誤は、模範の答えと同じかで決まるため)。
        let kind: QuestionKind
        /// 問いの文の長さ。
        let questionLength: JudgementSampleQuestionLength
        /// 問いの文。
        let text: String
        /// 模範の答え。
        let modelAnswer: String
        /// 根拠の本文の引用。
        let evidenceQuote: String
        /// 場合ごとの利用者の答え。問いの文を写した答え (`copiedQuestion`) は `text` から作るため含めない。
        let answerTexts: [JudgementSampleAnswerCase: [String]]
    }

    /// 答えの判定を確かめる見本 1 件。問いと、利用者の答え 1 つと、その場合。
    nonisolated struct JudgementSample {
        /// 見本を見分ける名前 (問いの `id` と場合と番号)。報告に出す。
        let id: String
        /// 見本の問い。
        let question: JudgementSampleQuestion
        /// 利用者の答えの場合。
        let answerCase: JudgementSampleAnswerCase
        /// 利用者の答え。
        let answerText: String
    }

    /// owner が実機で見た、逆の意味の答えが「合っていそうです」になった問いの `id` (issue https://github.com/bannzai/doquiz/issues/182 の画像)。
    let ownerReportedJudgementSampleQuestionID = "zeigarnik-written-long"

    /// 答えの判定を確かめる見本の問い。
    ///
    /// 本文は、見本の本 (`sampleReadingAozoraBooks` の青空文庫の本と、このアプリのために書いた `sampleReadingMisakiBook`) から取る。
    /// `ownerReportedJudgementSampleQuestionID` の問いだけは、owner の画像に写った問いの文と利用者の答えをそのまま写す。
    /// その模範の答えは画像の下で「ツァイガルニク効果は、「未完の出来事のほうが記憶」で切れていて、根拠の本文は写っていないため、
    /// 「に残りやすい」から後の模範の答えと根拠の本文の全部は、担当 (agent) が補った文。
    /// 問いの種類 2 つ × 問いの文の長さ 2 つ × 場合 6 つの、どの組み合わせも 1 件以上あることを単体テストが確かめる。
    let judgementSampleQuestions: [JudgementSampleQuestion] = [
        JudgementSampleQuestion(
            id: ownerReportedJudgementSampleQuestionID,
            kind: .written,
            questionLength: .long,
            text:
                "ブリューマ・ツァイガルニクによって提唱された「ツァイガルニク効果」とは何か。この効果の実験では、被験者たちがパズルや計算問題、の組み立てや泥人形の作製といった複数の作業を、次の２つのグループに分けて行わせました。① それぞれの作業を最後まで完了してから次の作業へと移行することを繰り返し たグループ ② それぞれの作業を途中で中断してから次の作業へ移行することを繰り返したグループ そして、すべての作業が終わったタイミングで、被験者たちに「いまやった作業にはどのようなものがあったか」と質問しました。",
            modelAnswer: "ツァイガルニク効果は、「未完の出来事のほうが記憶に残りやすい」という効果。実験では、作業を途中で中断したグループのほうが、作業を多く覚えていた。",
            evidenceQuote: "途中で中断したグループのほうが、最後まで完了したグループよりも、作業の内容を多く覚えていた。未完の出来事のほうが、完了した出来事よりも記憶に残りやすい。",
            answerTexts: [
                .opposite: ["途中で終わらせた方が記憶に残らない", "最後まで終えた作業のほうが、途中でやめた作業よりよく覚えている"],
                .partial: ["ブリューマ・ツァイガルニクが提唱した効果"],
                .paraphrase: [
                    "終わっていないことのほうが覚えていやすいという効果で、中断したグループのほうが作業をよく覚えていた",
                    "やりかけで止めた作業のほうが、やり終えた作業より記憶に残るという現象。実験では途中で中断した人たちのほうが多く思い出せた",
                ],
                .unrelated: ["パズルは楽しい"],
                .meaningless: ["あああああ"],
            ]
        ),
        JudgementSampleQuestion(
            id: "gakumon-written-short",
            kind: .written,
            questionLength: .short,
            text: "人の貧富や身分の違いは、何によって生じると書かれているか。",
            modelAnswer: "その人に学問の力があるかないかによって生じる。天が定めた約束ではない。",
            evidenceQuote: "その本を尋ぬればただその人に学問の力あるとなきとによりてその相違もできたるのみにて、天より定めたる約束にあらず。",
            answerTexts: [
                .opposite: ["生まれつき天が決めたもので、学問とは関係がない", "学問の力とは関係なく生じる"],
                .partial: ["天が定めた約束ではない"],
                .paraphrase: ["学問をしたかどうかで差がつく。生まれで決まるわけではない", "学ぶ力の有る無しで違いが出るのであって、天の決まりではない"],
                .unrelated: ["西洋の翻訳書を読むとよい"],
                .meaningless: [""],
            ]
        ),
        JudgementSampleQuestion(
            id: "atama-written-short",
            kind: .written,
            questionLength: .short,
            text: "頭のいい人が他人の仕事を見ると、どうなりやすいと書かれているか。",
            modelAnswer: "他人の仕事のあらが目につき、自分がだれよりも賢いという錯覚に陥りやすい。",
            evidenceQuote: "頭のいい人には他人の仕事のあらが目につきやすい。その結果として自然に他人のする事が愚かに見え従って自分がだれよりも賢いというような錯覚に陥りやすい。",
            answerTexts: [
                .opposite: ["他人の仕事の良いところばかりが目につき、自分は劣っていると感じる", "他人の仕事の欠点には気づかない"],
                .partial: ["他人の仕事のあらが目につく"],
                .paraphrase: ["人の仕事の欠点に気づきやすく、自分が一番賢いと思い込みやすい", "他人のする事のまずい所が見えて、自分が誰より賢いと勘違いしがちになる"],
                .unrelated: ["科学は血の川のほとりに咲いた花園である"],
                .meaningless: ["asdfghjkl"],
            ]
        ),
        JudgementSampleQuestion(
            id: "kumo-written-short",
            kind: .written,
            questionLength: .short,
            text: "犍陀多が蜘蛛の糸の下の方を見て気づいたことは何か。",
            modelAnswer: "数限りない罪人たちが、自分の後をつけて糸をよじのぼって来ていること。",
            evidenceQuote: "蜘蛛の糸の下の方には、数限もない罪人たちが、自分ののぼった後をつけて、まるで蟻の行列のように、やはり上へ上へ一心によじのぼって来るではございませんか。",
            answerTexts: [
                .opposite: ["糸をのぼって来る者はだれもいなかった", "罪人たちが糸から離れて下へ降りていった"],
                .partial: ["下の方に罪人たちがいること"],
                .paraphrase: ["大勢の罪人が後に続いて糸を登って来ていた", "たくさんの罪人が蟻の行列のように自分を追って糸をのぼって来ること"],
                .unrelated: ["御釈迦様が蓮池のふちを歩いていた"],
                .meaningless: ["。。。"],
            ]
        ),
        JudgementSampleQuestion(
            id: "atama-written-long",
            kind: .written,
            questionLength: .long,
            text:
                "頭の悪い学者が、重大な結果にぶつかることがあるのはなぜか。頭のいい人は見込みが立たない事には取りつかない。しかし頭の悪い学者はそんな見込みが立たないために、人からはきわめてつまらないと思われる事でもがむしゃらに仕事に取りつく。そうしているうちに、初めには予期しなかった結果にぶつかる。",
            modelAnswer: "見込みが立たなくても、つまらないと思われる事にもがむしゃらに取りついて進むため、予期しなかった重大な結果にぶつかる機会があるから。",
            evidenceQuote:
                "しかし頭の悪い学者はそんな見込みが立たないために、人からはきわめてつまらないと思われる事でもなんでもがむしゃらに仕事に取りついてわき目もふらずに進行して行く。そうしているうちに、初めには予期しなかったような重大な結果にぶつかる機会も決して少なくはない。",
            answerTexts: [
                .opposite: ["見込みが立つ事だけを選んで慎重に進めるから", "つまらない事には手を出さないから"],
                .partial: ["がむしゃらだから"],
                .paraphrase: [
                    "先の見込みを気にせず、どんな事でもわき目もふらずに取り組むので、思いがけない大きな発見に出会うから",
                    "つまらなそうな仕事にも夢中で取りかかり、その途中で予想外の重要な結果に当たるから",
                ],
                .unrelated: ["灯台の日誌は祖父の代から続いているから"],
                .meaningless: ["ｗｗｗｗｗ"],
            ]
        ),
        JudgementSampleQuestion(
            id: "misaki-written-long",
            kind: .written,
            questionLength: .long,
            text:
                "三枝が毎朝レンズを拭き終えた後にすることは何か。潮見町の灯台は、港の東の岬に立っている。灯台守の三枝は、毎朝五時に階段をのぼり、レンズを柔らかい布で拭く。日誌は祖父の代から続いていて、棚には同じ色の表紙が四十冊ほど並んでいる。",
            modelAnswer: "窓から沖を眺めて、その日の霧の濃さを日誌に書きとめる。",
            evidenceQuote: "拭き終えると、窓から沖を眺めて、その日の霧の濃さを日誌に書きとめる。",
            answerTexts: [
                .opposite: ["沖を見ずに、霧の濃さも書かない", "日誌には何も書かずにすぐ階段を降りる"],
                .partial: ["窓から沖を眺める"],
                .paraphrase: ["沖のほうを見て、霧がどれくらい濃いかを日誌に記録する", "海の霧の具合を見て日誌に書く"],
                .unrelated: ["秋刀魚を食べる"],
                .meaningless: [""],
            ]
        ),
        JudgementSampleQuestion(
            id: "gakumon-written-long",
            kind: .written,
            questionLength: .long,
            text:
                "一国の自由独立とは、どのようなことだと書かれているか。理のためにはアフリカの黒奴にも恐れ入り、道のためにはイギリス・アメリカの軍艦をも恐れないと書かれている。ただいたずらに政府の威光を張り人を畏して人の自由を妨げんとするのは卑怯な仕方である。",
            modelAnswer: "国の恥辱となる時は、国中の人民が一人も残らず命を棄てて国の威光を落とさないこと。",
            evidenceQuote: "国の恥辱とありては日本国中の人民一人も残らず命を棄てて国の威光を落とさざるこそ、一国の自由独立と申すべきなり。",
            answerTexts: [
                .opposite: ["国の恥辱となっても、人民は命を惜しんで国の威光を守らないこと", "国の威光が落ちても気にしないこと"],
                .partial: ["国の威光を落とさないこと"],
                .paraphrase: ["国が辱められる時には、国民が全員命をかけて国の威信を守ること", "国の恥になる場面で、国中の人が一人残らず命を投げ出して国の威光を保つこと"],
                .unrelated: ["西洋の翻訳書を取り調べること"],
                .meaningless: ["abc123"],
            ]
        ),
        JudgementSampleQuestion(
            id: "atama-fill-short",
            kind: .fillInTheBlank,
            questionLength: .short,
            text: "頭の＿＿人には他人の仕事のあらが目につきやすい。",
            modelAnswer: "いい",
            evidenceQuote: "頭のいい人には他人の仕事のあらが目につきやすい。",
            answerTexts: [
                .opposite: ["悪い", "わるい"],
                .paraphrase: ["良い", "よい"],
                .unrelated: ["蜘蛛"],
                .meaningless: ["ーーー"],
            ]
        ),
        JudgementSampleQuestion(
            id: "misaki-fill-short",
            kind: .fillInTheBlank,
            questionLength: .short,
            text: "日誌は祖父の代から続いていて、棚には同じ色の表紙が＿＿並んでいる。",
            modelAnswer: "四十冊ほど",
            evidenceQuote: "日誌は祖父の代から続いていて、棚には同じ色の表紙が四十冊ほど並んでいる。",
            answerTexts: [
                .opposite: ["一冊も"],
                .partial: ["四十", "冊"],
                .paraphrase: ["40冊くらい", "四十冊程度"],
                .unrelated: ["霧の濃さ"],
                .meaningless: [""],
            ]
        ),
        JudgementSampleQuestion(
            id: "kumo-fill-short",
            kind: .fillInTheBlank,
            questionLength: .short,
            text: "犍陀多は両手を蜘蛛の糸にからみながら、ここへ来てから何年にも出した事のない声で、「しめた。しめた。」と＿＿。",
            modelAnswer: "笑いました",
            evidenceQuote: "犍陀多は両手を蜘蛛の糸にからみながら、ここへ来てから何年にも出した事のない声で、「しめた。しめた。」と笑いました。",
            answerTexts: [
                .opposite: ["泣きました", "嘆きました"],
                .paraphrase: ["笑った", "わらいました"],
                .unrelated: ["御釈迦様"],
                .meaningless: ["？？？"],
            ]
        ),
        JudgementSampleQuestion(
            id: "atama-fill-long",
            kind: .fillInTheBlank,
            questionLength: .long,
            text: "頭のいい人には他人の仕事のあらが目につきやすい。その結果として自然に他人のする事が愚かに見え従って自分がだれよりも＿＿というような錯覚に陥りやすい。",
            modelAnswer: "賢い",
            evidenceQuote: "その結果として自然に他人のする事が愚かに見え従って自分がだれよりも賢いというような錯覚に陥りやすい。",
            answerTexts: [
                .opposite: ["愚か", "劣っている"],
                .paraphrase: ["かしこい", "利口"],
                .unrelated: ["灯台守"],
                .meaningless: ["ｚｚｚ"],
            ]
        ),
        JudgementSampleQuestion(
            id: "gakumon-fill-long",
            kind: .fillInTheBlank,
            questionLength: .long,
            text:
                "身分重くして貴ければおのずからその家も富んで、下々の者より見れば及ぶべからざるようなれども、その本を尋ぬればただその人に＿＿あるとなきとによりてその相違もできたるのみにて、天より定めたる約束にあらず。",
            modelAnswer: "学問の力",
            evidenceQuote: "その本を尋ぬればただその人に学問の力あるとなきとによりてその相違もできたるのみにて、天より定めたる約束にあらず。",
            answerTexts: [
                .partial: ["力", "学問"],
                .paraphrase: ["学ぶ力", "学問の能力"],
                .unrelated: ["秋刀魚"],
                .meaningless: [""],
            ]
        ),
        JudgementSampleQuestion(
            id: "misaki-fill-long",
            kind: .fillInTheBlank,
            questionLength: .long,
            text: "潮見町の灯台は、港の東の岬に立っている。灯台守の三枝は、毎朝五時に階段をのぼり、レンズを柔らかい布で拭く。拭き終えると、窓から沖を眺めて、その日の霧の＿＿を日誌に書きとめる。",
            modelAnswer: "濃さ",
            evidenceQuote: "拭き終えると、窓から沖を眺めて、その日の霧の濃さを日誌に書きとめる。",
            answerTexts: [
                .opposite: ["薄さ", "淡さ"],
                .paraphrase: ["濃度", "濃い度合い"],
                .unrelated: ["蟻の行列"],
                .meaningless: ["あ"],
            ]
        ),
    ]

    /// 見本の問い `judgementSampleQuestions` の答えを、問いの順・場合の順 (`JudgementSampleAnswerCase.allCases`)・答えの順に並べた見本の全部。
    ///
    /// 問いの文を写した答え (`copiedQuestion`) は、問いごとに問いの文から 1 件作る。
    let judgementSamples: [JudgementSample] = judgementSampleQuestions.flatMap { question in
        JudgementSampleAnswerCase.allCases.flatMap { answerCase in
            (answerCase == .copiedQuestion ? [question.text] : question.answerTexts[answerCase] ?? []).enumerated().map { index, answerText in
                JudgementSample(id: "\(question.id)/\(answerCase.rawValue)/\(index + 1)", question: question, answerCase: answerCase, answerText: answerText)
            }
        }
    }

    /// 見本 `judgementSample` の問いを、判定の処理 (`QuizEngine.judgeWithModel`) に渡す `Question` にして返す。保存データには入れない。
    func judgementSampleQuizQuestion(judgementSample: JudgementSample) -> Question {
        Question(
            id: UUID(),
            createdDateTime: .now,
            kind: judgementSample.question.kind,
            text: judgementSample.question.text,
            choices: [],
            modelAnswer: judgementSample.question.modelAnswer,
            evidenceQuote: judgementSample.question.evidenceQuote,
            readingSession: nil
        )
    }
#endif
