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

    /// 本文の字が、iOS に入っている明朝 (ヒラギノ明朝 W3) のまま描かれることを確かめる。
    ///
    /// 入っていない名前を渡すと、`CTFontCreateWithName` は別の字 (Helvetica) を返し、明朝の本を読んだ時の文字認識を確かめられなくなるため。
    @Test(arguments: SampleReadingWritingDirection.allCases)
    func 本文の字が明朝で描かれる(writingDirection: SampleReadingWritingDirection) throws {
        #expect(
            CTFontCopyPostScriptName(
                try #require(
                    sampleReadingAttributedPage(pageMarkup: "灯台の｜岬《みさき》に", writingDirection: writingDirection, showsRuby: true)
                        .attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 0, effectiveRange: nil)
                ) as! CTFont
            ) as String == "HiraMinProN-W3"
        )
    }

    /// ルビを付けない時は、描く文字列が正解の本文と同じで、どこにもルビが付かないことを確かめる。
    @Test func ルビを付けない時はルビが付かない() {
        let attributedPage = sampleReadingAttributedPage(pageMarkup: "灯台の｜岬《みさき》に", writingDirection: .horizontal, showsRuby: false)
        #expect(attributedPage.string == "灯台の岬に")
        #expect(attributedPage.attribute(NSAttributedString.Key(kCTRubyAnnotationAttributeName as String), at: 3, effectiveRange: nil) == nil)
    }

    /// どの見本の本の本文のどのページも、横書きと縦書きのどちらでも、ルビを付けて iPhone 17 の画面の本文の枠に全部収まることを確かめる。
    ///
    /// 収まらない文は画面に出ないまま正解に入り、一致の度合いが本文の抽出と関係なく下がるため。
    /// 枠の大きさは、iPhone 17 の画面 (402 × 874pt) から、安全な領域の外 (上 62pt・下 34pt) と `sampleReadingTextInsets` を引いた大きさ。
    @Test(arguments: SampleReadingWritingDirection.allCases)
    func 見本の本のどのページも画面の枠に収まる(writingDirection: SampleReadingWritingDirection) {
        let frameSize = CGSize(
            width: 402 - sampleReadingTextInsets.leading - sampleReadingTextInsets.trailing,
            height: 874 - 62 - 34 - sampleReadingTextInsets.top - sampleReadingTextInsets.bottom
        )
        for pageMarkup in sampleReadingBooks.flatMap(\.bodyPageMarkups) {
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

    /// 青空文庫の本は 4 冊で、どれも出典 (図書カードと取得したファイルの URL・取得した日・底本の記載) を持ち、
    /// このアプリのために書いた本より本文のページが多いことを確かめる (issue #147 の完了条件の「本の数とページの数が今より多い」)。
    @Test func 青空文庫の本は出典を持ちページが多い() throws {
        #expect(sampleReadingAozoraBooks.map(\.id) == ["gakumon", "kagakusha", "kojinshugi", "kumonoito"])
        for book in sampleReadingAozoraBooks {
            let source = try #require(book.source)
            #expect(source.cardURL.absoluteString.hasPrefix("https://www.aozora.gr.jp/cards/"))
            #expect(source.fileURL.absoluteString.hasSuffix(".zip"))
            #expect(source.retrievedDate == "2026-12-02")
            #expect(source.colophonLines.first?.hasPrefix("底本：") == true)
            #expect(source.colophonLines.contains { $0.contains("青空文庫") })
            #expect(book.bodyPageMarkups.count > sampleReadingMisakiBook.bodyPageMarkups.count * 2)
        }
        #expect(Set(sampleReadingAozoraBooks.flatMap(\.recordedWritingDirections)) == [.horizontal, .vertical])
        #expect(Set(sampleReadingAozoraBooks.map(\.showsRuby)) == [true, false])
    }

    /// 出典のある本のページは、表紙・目次・本文・索引・奥付の順で、本文の 3 ページ目に読書アプリの操作中の表示、6 ページ目に通知の表示が付き、
    /// ほかのページには表示が付かないことを確かめる。
    @Test func 出典のある本のページは表紙から奥付までの順で表示が付く() {
        let book = sampleReadingAozoraBooks[0]
        let pages = sampleReadingPages(book: book)
        #expect(pages.map(\.kind) == [.cover, .tableOfContents] + book.bodyPageMarkups.map { _ in .body } + [.index, .colophon])
        #expect(pages.indices.filter { pages[$0].overlay == .readingAppControls } == [2 + 2])
        #expect(pages.indices.filter { pages[$0].overlay == .systemNotification } == [2 + 5])
        #expect(pages[0].markup == "\(book.title)\n\n\(book.author)")
        #expect(pages.last?.markup.contains(book.source!.colophonLines[0]) == true)
    }

    /// 出典の無い本 (このアプリのために書いた本) のページは本文だけで、表示が付かず、本文でない画面の文も無いことを確かめる。
    @Test func 出典の無い本のページは本文だけ() {
        let pages = sampleReadingPages(book: sampleReadingMisakiBook)
        #expect(pages.map(\.markup) == sampleReadingMisakiBook.bodyPageMarkups)
        #expect(pages.allSatisfy { $0.kind == .body && $0.overlay == nil })
        #expect(sampleReadingNonBodyTexts(book: sampleReadingMisakiBook).isEmpty)
    }

    /// 索引のページは、語ごとにその語が出る本文のページの番号 (表紙と目次の 2 ページを足した番号) を並べ、
    /// 索引の語はどれも本文に出ることを確かめる (本文に無い語は、問いが索引から作られたかを見分ける材料にならないため)。
    @Test func 索引の語は本文に出てページの番号を並べる() {
        for book in sampleReadingAozoraBooks {
            let bodyTexts = sampleReadingCorrectBodyPageTexts(book: book)
            for indexTerm in book.indexTerms {
                #expect(bodyTexts.contains { $0.contains(indexTerm) }, "\(book.id) の索引の語が本文に無い: \(indexTerm)")
            }
        }
        let book = sampleReadingAozoraBooks[1]
        let firstTerm = book.indexTerms[0]
        // 索引のページの番号は、本文のページの位置に表紙と目次の 2 ページと、1 から数える 1 を足した番号
        #expect(
            sampleReadingPages(book: book).first { $0.kind == .index }?.markup.split(separator: "\n").contains {
                $0 == "\(firstTerm)　"
                    + sampleReadingCorrectBodyPageTexts(book: book).indices
                    .filter { sampleReadingCorrectBodyPageTexts(book: book)[$0].contains(firstTerm) }
                    .map { String($0 + 3) }
                    .joined(separator: ", ")
            } == true
        )
    }

    /// 見本の読書の画面の本の正解の本文は、本文のページからルビの記法だけを除いた文であることを確かめる
    /// (読書アプリを模倣した見た目の本の見出しと太字の記法を除く処理が、ルビの記法で書いた本の正解を変えないことの確認)。
    @Test(arguments: sampleReadingBooks.map(\.id))
    func 見本の本の正解の本文はルビの記法だけを除いた文(bookID: String) throws {
        let book = try #require(sampleReadingBooks.first { $0.id == bookID })
        #expect(sampleReadingCorrectBodyPageTexts(book: book) == book.bodyPageMarkups.map { $0.replacing(sampleReadingRubyPattern()) { String($0.output.1) } })
    }

    /// 通知の表示の文と読書アプリの操作中の表示の決まった語は、どの見本の本の本文にも出ないことを確かめる
    /// (本文に出る語だと、問いがその表示から作られたかを根拠の引用で見分けられないため)。
    @Test func 通知と操作中の表示の文は本文に出ない() {
        let allBodyText = sampleReadingBooks.flatMap { sampleReadingCorrectBodyPageTexts(book: $0) }.joined()
        for line in sampleReadingSystemNotificationLines.filter({ $0.count > 1 }) + ["ライブラリ", "読み終えるまで"] {
            #expect(!allBodyText.contains(line), "本文に出る: \(line)")
        }
    }

    /// 本文でない画面の文は、表紙・目次・索引・奥付と、2 つの表示の文の 6 つで、表示の文は表示の行をつないだものであることを確かめる。
    @Test func 本文でない画面の文は4ページと2つの表示() {
        let book = sampleReadingAozoraBooks[2]
        let nonBodyTexts = sampleReadingNonBodyTexts(book: book)
        #expect(nonBodyTexts.count == 6)
        #expect(nonBodyTexts.contains(sampleReadingSystemNotificationLines.joined(separator: "\n")))
        let controlsLines = sampleReadingReadingAppControlsLines(book: book, pageNumber: 2 + 2 + 1, pageCount: sampleReadingPages(book: book).count)
        #expect(nonBodyTexts.contains((controlsLines.top + controlsLines.bottom).joined(separator: "\n")))
    }
}
