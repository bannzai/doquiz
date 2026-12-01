#if DEBUG
    import CoreText
    import Foundation
    // 品質チェックの macOS アプリ (`DoquizQualityCheck`) とこのファイルを共有するため、段落の書式 (NSMutableParagraphStyle) をどちらの OS でも読み込む。
    #if canImport(UIKit)
        import UIKit
    #else
        import AppKit
    #endif

    /// 開発者メニューの見本の読書の画面に出す本の名前。
    let sampleReadingBookTitle = "岬の灯りと霧の日誌"

    /// 見本の読書の画面に出す本の、ページごとの本文。読む順。
    ///
    /// 文はこのファイルのために書いたもので、実際の本の本文ではない。
    /// ルビは「｜親文字《ルビ》」の形で書く (`sampleReadingRubyPattern`)。正解の本文はルビを除いたもの (`sampleReadingCorrectPageText`)。
    /// 1 ページの文字数は、iPhone 17 の画面に 20pt の文字で横書きと縦書きのどちらでも 1 画面に収まる量にしている
    /// (収まらないと、画面に出ない文が正解に入り、一致の度合いが本文の抽出の良し悪しと関係なく下がるため)。
    let sampleReadingPageMarkups = [
        "　｜潮見《しおみ》町の灯台は、港の東の｜岬《みさき》に立っている。灯台守の三枝は、毎朝五時に階段をのぼり、レンズを柔らかい布で拭く。\n　拭き終えると、窓から沖を眺めて、その日の霧の濃さを日誌に書きとめる。日誌は祖父の代から続いていて、棚には同じ色の表紙が四十冊ほど並んでいる。",
        "　霧の濃い日は、灯りだけでは船に届かない。三枝は｜霧笛《むてき》を三十秒おきに鳴らし、沖の漁船に岬の位置を知らせた。\n　ある冬の朝、霧笛の音に混じって、遠くから汽笛が二度返ってきた。三枝は双眼鏡を手に取ったが、白い壁のような霧の向こうには何も見えなかった。",
        "　昼すぎに霧が晴れると、港に見慣れない小さな船が着いていた。船長は若い女の人で、｜千尋《ちひろ》と名乗った。\n　千尋は、霧の中で灯台の音を頼りに進路を決めたと話した。音が途切れずに続いていたので、岬の岩を避けて港へ入ることができたのだという。",
        "　その夜、三枝は日誌を開いて、千尋の船のことを書き足した。祖父の日誌をさかのぼると、同じように霧の日に汽笛が返ってきた記録が何度も見つかった。\n　祖父はそのたびに、音を鳴らし続けた時間と、船が港に着いた時刻を｜丁寧《ていねい》に並べて書いていた。",
        "　翌朝、三枝は霧笛を鳴らす間隔を記した表を作り直した。祖父の記録から、霧が濃い日ほど短い間隔で鳴らした方が、船が早く港に着いていると分かったからだ。\n　表を壁に貼ると、三枝はいつものように階段をのぼり、レンズを拭いて、日誌の新しい｜頁《ページ》を開いた。",
    ]

    /// 見本の本文のルビの記法「｜親文字《ルビ》」を返す。1 つ目の取り出しが親文字、2 つ目がルビ。
    ///
    /// 定数ではなく関数にしているのは、`Regex` が `Sendable` でなく、大域の定数に置けないため。
    nonisolated func sampleReadingRubyPattern() -> Regex<(Substring, Substring, Substring)> {
        /｜([^｜《》]+)《([^｜《》]+)》/
    }

    /// ルビの記法を含む `pageMarkup` から、ルビを除いて親文字だけを残した本文を返す。見本の録画と比べる正解の本文に使う。
    nonisolated func sampleReadingCorrectPageText(pageMarkup: String) -> String {
        pageMarkup.replacing(sampleReadingRubyPattern()) { String($0.output.1) }
    }

    /// 見本の読書の画面の書き方の向き。
    nonisolated enum SampleReadingWritingDirection: String, CaseIterable, Codable {
        /// 横書き。行は上から下へ進み、ページは左へ送る。
        case horizontal
        /// 縦書き。行は右から左へ進み、ページは右へ送る。
        case vertical
    }

    /// 見本の読書の画面で、本文の文字の大きさ (pt)。電子書籍のアプリの初期の大きさに近い値にしている。
    let sampleReadingFontSize: CGFloat = 20

    /// `pageMarkup` を、見本の読書の画面に描く文字列にして返す。
    ///
    /// - Parameters:
    ///   - writingDirection: 縦書きの時は、句読点などを縦書きの形にする
    ///   - showsRuby: true の時はルビの記法の所に親文字の上 (縦書きでは右) へルビを付け、false の時は親文字だけを描く
    func sampleReadingAttributedPage(pageMarkup: String, writingDirection: SampleReadingWritingDirection, showsRuby: Bool) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        // 行の間を空けるのは、ルビを行の間に収め、電子書籍のアプリに近い詰まり具合にするため。
        paragraphStyle.lineSpacing = sampleReadingFontSize * 0.8
        let attributes: [NSAttributedString.Key: Any] = [
            // ヒラギノ明朝は iOS に入っている明朝体で、電子書籍の本文の多くが使う明朝体に近い見た目で縦書きとルビを描けるため。
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HiraginoMinchoProN-W3" as CFString, sampleReadingFontSize, nil),
            // 真っ黒より少し明るい色は、電子書籍のアプリの初期の文字色に近く、紙の色の背景 (`SampleReadingView`) との差を実物に近づけるため。
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1),
            NSAttributedString.Key(kCTVerticalFormsAttributeName as String): writingDirection == .vertical,
            .paragraphStyle: paragraphStyle,
        ]
        let page = NSMutableAttributedString()
        var restStart = pageMarkup.startIndex
        for match in pageMarkup.matches(of: sampleReadingRubyPattern()) {
            page.append(NSAttributedString(string: String(pageMarkup[restStart..<match.range.lowerBound]), attributes: attributes))
            var rubyAttributes = attributes
            if showsRuby {
                rubyAttributes[NSAttributedString.Key(kCTRubyAnnotationAttributeName as String)] = CTRubyAnnotationCreateWithAttributes(
                    .auto,
                    .auto,
                    .before,
                    String(match.output.2) as CFString,
                    // 0.5 は、ルビを親文字の半分の大きさで組む日本語の組版の慣例 (JIS X 4051 は、ルビの大きさを原則として親文字の半分にする) に合わせたため。
                    [kCTRubyAnnotationSizeFactorAttributeName as String: 0.5] as CFDictionary
                )
            }
            page.append(NSAttributedString(string: String(match.output.1), attributes: rubyAttributes))
            restStart = match.range.upperBound
        }
        page.append(NSAttributedString(string: String(pageMarkup[restStart...]), attributes: attributes))
        return page
    }
#endif
