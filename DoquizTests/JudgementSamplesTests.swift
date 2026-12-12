import Foundation
import Testing

@testable import Doquiz

/// 答えの判定を確かめる見本 (`judgementSamples`) が、issue https://github.com/bannzai/doquiz/issues/182 の完了条件の組み合わせを全部持つことを確かめる。
struct JudgementSamplesTests {
    /// 場合 6 つ × 問いの種類 2 つ (穴埋め・記述) × 問いの文の長さ 2 つの、どの組み合わせにも見本が 1 件以上ある。
    @Test func どの組み合わせにも見本がある() {
        #expect(
            JudgementSampleAnswerCase.allCases.flatMap { answerCase in
                [QuestionKind.fillInTheBlank, .written].flatMap { questionKind in
                    JudgementSampleQuestionLength.allCases.compactMap { questionLength in
                        judgementSamples.contains {
                            $0.answerCase == answerCase && $0.question.kind == questionKind && $0.question.questionLength == questionLength
                        } ? nil : "\(answerCase.rawValue) × \(questionKind.rawValue) × \(questionLength.rawValue)"
                    }
                }
            }.isEmpty
        )
    }

    /// 判定の見本は穴埋めと記述だけにする (四択と要約の正誤はモデルで判定しないため)。
    @Test func 見本は穴埋めと記述だけ() {
        #expect(Set(judgementSampleQuestions.map(\.kind)) == [.fillInTheBlank, .written])
    }

    /// 期待する判定は、同じ意味の言い換えだけを合っているとし、逆の意味と一部だけ合っている答えを含むほかを合っていないとする。
    @Test func 合っているとするのは言い換えだけ() {
        #expect(JudgementSampleAnswerCase.allCases.filter(\.expectsCorrect) == [.paraphrase])
    }

    /// owner が実機で見た問いの見本があり、owner の画像の答え「途中で終わらせた方が記憶に残らない」を逆の意味の答えとして持つ。
    @Test func ownerの画像の問いと答えがある() throws {
        let ownerReportedQuestion = try #require(judgementSampleQuestions.first { $0.id == ownerReportedJudgementSampleQuestionID })
        #expect(ownerReportedQuestion.kind == .written)
        #expect(ownerReportedQuestion.questionLength == .long)
        #expect(ownerReportedQuestion.answerTexts[.opposite]?.contains("途中で終わらせた方が記憶に残らない") == true)
    }

    /// 見本の名前は互いに違い、問いの文を写した答えは問いごとに問いの文そのものになる。
    @Test func 見本の名前は重ならず問いの写しは問いの文になる() {
        #expect(Set(judgementSamples.map(\.id)).count == judgementSamples.count)
        #expect(judgementSamples.filter { $0.answerCase == .copiedQuestion }.allSatisfy { $0.answerText == $0.question.text })
        #expect(judgementSamples.filter { $0.answerCase == .copiedQuestion }.count == judgementSampleQuestions.count)
    }

    /// 見本の根拠の本文は、穴埋めでは問いの文の空欄に模範の答えを入れた文を含む (見本の問いが、アプリが作る穴埋めの形と同じであることを確かめるため)。
    @Test func 穴埋めの見本は空欄に模範の答えを入れると根拠の本文になる() {
        #expect(
            judgementSampleQuestions.filter { $0.kind == .fillInTheBlank }.filter { question in
                !question.text.replacing("＿＿", with: question.modelAnswer).contains(question.evidenceQuote.replacing("。", with: ""))
                    && !question.evidenceQuote.contains(question.text.replacing("＿＿", with: question.modelAnswer))
            }.isEmpty
        )
    }
}
