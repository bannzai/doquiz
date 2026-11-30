import CoreText
import Foundation
import Testing

@testable import Doquiz

/// 見本の読書の画面の本文 (ルビの記法・描く文字列・画面に収まるか) と、録画と比べる一致の度合いの求め方を確かめる。
@MainActor struct SampleReadingBookTests {
    /// ルビの記法「｜親文字《ルビ》」から、ルビを除いて親文字だけが残ることを確かめる。
    @Test func ルビの記法から親文字だけが残る() {
        #expect(sampleReadingCorrectPageText(pageMarkup: "｜潮見《しおみ》町の｜岬《みさき》") == "潮見町の岬")
    }

    /// 「｜」か「《》」の片方しか無い文は、ルビの記法として扱わず、そのまま残ることを確かめる。
    @Test func 記法が欠けた文はそのまま残る() {
        #expect(sampleReadingCorrectPageText(pageMarkup: "｜潮見町の岬") == "｜潮見町の岬")
        #expect(sampleReadingCorrectPageText(pageMarkup: "潮見《しおみ》町") == "潮見《しおみ》町")
    }

    /// ルビを付ける時は、描く文字列が正解の本文と同じで、親文字の範囲にだけルビが付くことを確かめる。
    @Test func ルビを付ける時は親文字にだけルビが付く() {
        let attributedPage = sampleReadingAttributedPage(pageMarkup: "灯台の｜岬《みさき》に", writingDirection: .horizontal, showsRuby: true)
        #expect(attributedPage.string == "灯台の岬に")
        #expect(attributedPage.attribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), at: 3, effectiveRange: nil) != nil)
        #expect(attributedPage.attribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), at: 2, effectiveRange: nil) == nil)
        #expect(attributedPage.attribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), at: 4, effectiveRange: nil) == nil)
    }

    /// ルビを付けない時は、描く文字列が正解の本文と同じで、どこにもルビが付かないことを確かめる。
    @Test func ルビを付けない時はルビが付かない() {
        let attributedPage = sampleReadingAttributedPage(pageMarkup: "灯台の｜岬《みさき》に", writingDirection: .horizontal, showsRuby: false)
        #expect(attributedPage.string == "灯台の岬に")
        #expect(attributedPage.attribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), at: 3, effectiveRange: nil) == nil)
    }

    /// 見本の本のどのページも、横書きと縦書きのどちらでも、ルビを付けて iPhone 17 の画面の本文の枠に全部収まることを確かめる。
    ///
    /// 収まらない文は画面に出ないまま正解に入り、一致の度合いが本文の抽出と関係なく下がるため。
    /// 枠の大きさは、iPhone 17 の画面 (402 × 874pt) から、安全な領域の外 (上 62pt・下 34pt) と `sampleReadingTextInsets` を引いた大きさ。
    @Test(arguments: SampleReadingWritingDirection.allCases)
    func 見本の本のどのページも画面の枠に収まる(writingDirection: SampleReadingWritingDirection) {
        let frameSize = CGSize(
            width: 402 - sampleReadingTextInsets.leading - sampleReadingTextInsets.trailing,
            height: 874 - 62 - 34 - sampleReadingTextInsets.top - sampleReadingTextInsets.bottom
        )
        for pageMarkup in sampleReadingPageMarkups {
            let attributedPage = sampleReadingAttributedPage(pageMarkup: pageMarkup, writingDirection: writingDirection, showsRuby: true)
            #expect(
                CTFrameGetVisibleStringRange(sampleReadingFrame(attributedPage: attributedPage, writingDirection: writingDirection, size: frameSize)).length
                    == attributedPage.length,
                "\(writingDirection) で枠に収まらないページ: \(pageMarkup)"
            )
        }
    }

    /// 同じ本文は、空白と改行の違いだけなら一致の度合いが 1 になることを確かめる。
    @Test func 空白と改行の違いだけなら一致の度合いは1() {
        #expect(sampleReadingMatchRate(text: "灯台守は\n毎朝 霧を書く", correctText: "　灯台守は毎朝霧を書く") == 1)
    }

    /// 10 文字のうち 1 文字を置き換えた本文は 0.9、1 文字足りない 4 文字の正解に 1 文字足した本文は 0.8、何も無い本文は 0 になることを確かめる。
    @Test func 違う文字の数で一致の度合いが下がる() {
        #expect(sampleReadingMatchRate(text: "灯台守は毎朝霧を書く", correctText: "灯台守は毎晩霧を書く") == 0.9)
        #expect(sampleReadingMatchRate(text: "灯台守は毎", correctText: "灯台守は") == 0.8)
        #expect(sampleReadingMatchRate(text: "", correctText: "灯台守") == 0)
        #expect(sampleReadingMatchRate(text: "灯台守", correctText: "") == 0)
    }

    /// 両方とも空 (空白と改行だけを含む) の時は、一致の度合いが 1 になることを確かめる。
    @Test func 両方とも空なら一致の度合いは1() {
        #expect(sampleReadingMatchRate(text: " \n", correctText: "") == 1)
    }
}
