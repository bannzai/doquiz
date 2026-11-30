import XCTest

/// 入力欄 `element` を押し、キーボードの入力先が `element` に移ってから `text` を打つ。
///
/// 押した直後は入力欄にまだキーボードの入力先が移っていないことがあり、そのまま打つと
/// 「Neither element nor any descendant has keyboard focus」で失敗する
/// (実例: https://github.com/bannzai/doquiz/actions/runs/44496480547 )。
/// CI では、押した後に入力先が 30 秒以上移らないままのこと
/// (https://github.com/bannzai/doquiz/actions/runs/46167028616 ) と、
/// 入力先を確かめる 1 回の問い合わせに 10 秒以上かかり、待ちの上限までに確かめ直せないこと
/// (https://github.com/bannzai/doquiz/actions/runs/46409004541 ) があった。
/// そのため、入力先を確かめ終えるたびに、移っていなければもう一度押し、`sameScreenChangeWaitTimeout` を
/// 過ぎるまで繰り返す。入力先が移っている欄は押さない。
/// 待ちの上限を過ぎても入力先が移らない時はテストを失敗にして、文字は打たない。
@MainActor
func typeTextAfterKeyboardFocus(element: XCUIElement, text: String, file: StaticString = #filePath, line: UInt = #line) {
    let deadline = Date().addingTimeInterval(sameScreenChangeWaitTimeout)
    element.tap()
    while (element.value(forKey: "hasKeyboardFocus") as? Bool) != true {
        guard Date() < deadline else {
            XCTFail("\(element) にキーボードの入力先が移らなかった", file: file, line: line)
            return
        }
        element.tap()
    }
    element.typeText(text)
}
