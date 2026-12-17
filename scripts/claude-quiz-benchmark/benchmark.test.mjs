// benchmark.mjs の、モデルを呼ばない部分 (指示の文のずれの検出・見本の読み取り・問いの検査・答えの形の検査・判定を頼む文・モデルの呼び出しの結果の扱い) のテスト。
// 実行: node --test scripts/claude-quiz-benchmark/benchmark.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { findPromptMismatches, readSampleBooks, readJudgementSamples, makeJudgementPrompt, inspectQuestion, callModel, readSentencePunctuationCharacters, answerFormMismatch, swiftCharactersWithoutWhitespace } from "./benchmark.mjs";

const repositoryRoot = new URL("../../", import.meta.url);
/** リポジトリの根からの相対パス `path` のファイルを UTF-8 の文字列で読む。 */
const readSwift = (path) => readFileSync(new URL(path, repositoryRoot), "utf8");
const promptSwiftSource = readSwift("Doquiz/Quiz/QuizPrompt.swift") + readSwift("Doquiz/Quiz/FoundationModelsQuizEngine.swift");

test("写した指示の文と出力の形の説明は、アプリの Swift のファイルとずれていない", () => {
  assert.deepEqual(findPromptMismatches(promptSwiftSource), []);
});

test("アプリの指示の文の 1 文が変わると、その文をずれとして返す", () => {
  assert.deepEqual(
    findPromptMismatches(promptSwiftSource.replace("選択肢の先頭に「A.」「1)」のような記号を付けない", "選択肢の頭に「A.」「1)」のような記号を付けない")),
    ["選択肢の先頭に「A.」「1)」のような記号を付けない"],
  );
});

test("アプリの判定の指示の文の 1 行が変わると (同じ行を持つ別の候補の文も変わると)、その行をずれとして返す", () => {
  assert.ok(
    findPromptMismatches(promptSwiftSource.replaceAll("- 問いと関係の無いことを述べている", "- 問いと無関係なことを述べている")).includes(
      "- 問いと関係の無いことを述べている",
    ),
  );
});

test("見本の本を 4 冊読み、ルビは親文字だけを残す", () => {
  const sampleBooks = readSampleBooks(readSwift("Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift"));
  assert.deepEqual(
    sampleBooks.map((sampleBook) => sampleBook.id),
    ["gakumon", "kagakusha", "kojinshugi", "kumonoito"],
  );
  assert.ok(sampleBooks.every((sampleBook) => sampleBook.bodyText.length > 800 && !/[｜《》]/.test(sampleBook.bodyText)));
});

test("ルビは「｜親文字《ルビ》」を親文字にする", () => {
  const [sampleBook] = readSampleBooks('id: "x",\n title: "題",\n bodyPageMarkups: [\n "｜御釈迦様《おしゃかさま》は",\n ]');
  assert.equal(sampleBook.bodyText, "御釈迦様は");
});

test("見本の本を 1 冊も読めない時は throw する", () => {
  assert.throws(() => readSampleBooks("let sampleReadingAozoraBooks = []"), /1 冊も読めません/);
});

test("判定の見本を、問い 13 個と答え 99 件 (問いの文を写した答え 13 件を含む) で読む", () => {
  const judgementSamples = readJudgementSamples(readSwift("Doquiz/DeveloperMenu/JudgementSamples.swift"));
  assert.equal(new Set(judgementSamples.map((judgementSample) => judgementSample.question.id)).size, 13);
  assert.equal(judgementSamples.length, 99);
  assert.equal(judgementSamples.filter((judgementSample) => judgementSample.answerCase === "copiedQuestion").length, 13);
  const ownerReported = judgementSamples.find((judgementSample) => judgementSample.id === "zeigarnik-written-long/opposite/1");
  assert.equal(ownerReported.answerText, "途中で終わらせた方が記憶に残らない");
  assert.ok(ownerReported.question.text.endsWith("と質問しました。"));
  assert.equal(judgementSamples.find((judgementSample) => judgementSample.id === "gakumon-written-short/meaningless/1").answerText, "");
});

test("判定の見本を 1 件も読めない時は throw する", () => {
  assert.throws(() => readJudgementSamples("let judgementSampleQuestions: [JudgementSampleQuestion] = []"), /1 件も読めません/);
});

test("判定を頼む文は、問い・模範の答え・根拠・利用者の答えを 1 行ずつ並べる", () => {
  assert.equal(
    makeJudgementPrompt({ question: { text: "問", modelAnswer: "模", evidenceQuote: "根" }, answerText: "答" }),
    "問い: 問\n模範の答え: 模\n根拠の本文: 根\n利用者の答え: 答",
  );
});

/** 問題の無い問いを種類ごとに作る。`overrides` で 1 項目だけ変えて、検査の片側を確かめる。 */
function makeGenerated(questionKind, overrides = {}) {
  return {
    ...{
    comprehension: { evidenceQuote: "空は青い。", questionText: "空は何色か。", modelAnswer: "青", wrongChoices: ["赤", "緑", "黄"] },
    written: { evidenceQuote: "空は青い。", questionText: "空は何色か。", modelAnswer: "空は青い。" },
    summaryTrueFalse: { evidenceQuote: "空は青い。", questionText: "空は青いと書かれている。", modelAnswer: "正しい" },
    fillInTheBlank: { evidenceQuote: "空は青い。", questionText: "空は＿＿。", modelAnswer: "青い" },
  }[questionKind],
    ...overrides,
  };
}
const bodyText = "空は青い。海は広い。";

test("問題の無い問いは、どの種類も問題を返さない", () => {
  for (const questionKind of ["comprehension", "written", "summaryTrueFalse", "fillInTheBlank"]) {
    assert.deepEqual(inspectQuestion({ questionKind, generated: makeGenerated(questionKind), bodyText }), [], questionKind);
  }
});

test("根拠の引用が本文にそのまま無い時は問題にする", () => {
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { evidenceQuote: "空は蒼い。" }), bodyText }), [
    "evidenceQuote が本文にそのまま無い",
  ]);
});

test("根拠の引用が空か空白だけの時は、本文に含まれていても問題にし、1 文字の引用は本文にあれば通す", () => {
  for (const evidenceQuote of ["", " 　"]) {
    assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { evidenceQuote }), bodyText }), ["evidenceQuote が空"]);
  }
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { evidenceQuote: "空" }), bodyText }), []);
});

test("空欄は穴埋めにだけあり、ほかの種類にあれば、穴埋めに無ければ問題にする", () => {
  assert.ok(
    inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText: "空は＿＿か。" }), bodyText }).includes("空欄「＿＿」の有無が種類と合わない"),
  );
  assert.ok(
    inspectQuestion({ questionKind: "fillInTheBlank", generated: makeGenerated("fillInTheBlank", { questionText: "空は青い。" }), bodyText }).includes(
      "空欄「＿＿」の有無が種類と合わない",
    ),
  );
});

test("問いの文は 80 文字までで、81 文字は問題にし、穴埋めは長さを問わない", () => {
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText: `${"あ".repeat(78)}か。` }), bodyText }), []);
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText: `${"あ".repeat(79)}か。` }), bodyText }), [
    "questionText が 80 文字を超える",
  ]);
  assert.deepEqual(
    inspectQuestion({
      questionKind: "fillInTheBlank",
      generated: { evidenceQuote: "空。", questionText: `${"い".repeat(90)}＿＿。`, modelAnswer: "空" },
      bodyText: `${"い".repeat(90)}空。`,
    }),
    [],
  );
});

test("問いの文の長さは空白を除いて数え、仮名を含まない文 (英語) は数えない", () => {
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText: `${"あ ".repeat(78)}か。` }), bodyText }), []);
  assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText: `${"Why ".repeat(30)}?` }), bodyText }), []);
});

const sentencePunctuationCharacters = readSentencePunctuationCharacters(readSwift("Doquiz/Quiz/QuizPrompt.swift"));
const formQuestion = { text: "ザイガルニク効果とは何か？", modelAnswer: "途中の作業ほど覚えている" };

test("アプリの文の区切りと括弧の記号を読み、読めない時は throw する", () => {
  assert.ok(["。", "？", "「", ")"].every((character) => sentencePunctuationCharacters.has(character)));
  assert.throws(() => readSentencePunctuationCharacters(""), /sentencePunctuationCharacters/);
});

test("答えの形の検査は、空・区切りの記号だけ・同じ 1 文字の並び・問いの写しを弾き、似ているが意味を持ち得る答えは通す", () => {
  const isMismatch = (answerText, question = formQuestion) => answerFormMismatch({ question, answerText, sentencePunctuationCharacters });
  assert.ok(isMismatch(" "));
  assert.ok(isMismatch("。。。"));
  assert.equal(isMismatch("。"), false);
  assert.equal(isMismatch("+-"), false);
  assert.ok(isMismatch("あああ"));
  assert.equal(isMismatch("ああ"), false);
  assert.equal(isMismatch("111"), false);
  assert.equal(isMismatch("DDD"), false);
  assert.equal(isMismatch("ははは", { ...formQuestion, modelAnswer: "ハハハ" }), false);
  assert.ok(isMismatch("ザイガルニク 効果とは何か？"));
  assert.equal(isMismatch("ザイガルニク効果とは何か"), false);
  assert.equal(isMismatch("。。。", { ...formQuestion, modelAnswer: "。。。" }), false);
});

test("区切りの記号の宣言に「\"]\"」があっても、行の末尾まで読む", () => {
  assert.deepEqual([...readSentencePunctuationCharacters('private let sentencePunctuationCharacters: Set<Character> = ["。", "]", "?"]\n')], ["。", "]", "?"]);
});

/**
 * アプリのテスト (DoquizTests/QuizPromptTests.swift) の、答えの形の検査の引数の表を読み、問いの文・模範の答え・答え・期待する結果の一覧にする。
 * Swift の検査の条件を変えるとこの表も変わるため、JS の写しと比べてずれに気づく。
 */
function readSwiftAnswerFormTable() {
  const swiftTestSource = readSwift("DoquizTests/QuizPromptTests.swift");
  const tableOf = (testName) => swiftTestSource.slice(swiftTestSource.lastIndexOf("@Test(arguments:", swiftTestSource.indexOf(`func ${testName}(`)), swiftTestSource.indexOf(`func ${testName}(`));
  const literal = String.raw`"((?:[^"\\]|\\.)*)"`;
  return [
    ...[...tableOf("答えの形だけで合っていないと決める").matchAll(new RegExp(String.raw`\(\s*${literal}\s*,\s*(true|false)\s*\)`, "g"))].map((match) => ({
      question: { text: "吾輩は＿＿である。", modelAnswer: "猫" },
      answerText: JSON.parse(`"${match[1]}"`),
      isMismatch: match[2] === "true",
    })),
    ...[...tableOf("模範の答えと同じ答えは形で決めない").matchAll(new RegExp(String.raw`\(\s*${literal}\s*,\s*${literal}\s*,\s*(true|false)\s*\)`, "g"))].map((match) => ({
      question: { text: "正解の記号は＿＿である。", modelAnswer: JSON.parse(`"${match[1]}"`) },
      answerText: JSON.parse(`"${match[2]}"`),
      isMismatch: match[3] === "true",
    })),
  ];
}

test("答えの形の検査は、アプリのテストの表 (21 件と 10 件) と全部同じ結果を返す", () => {
  const swiftAnswerFormTable = readSwiftAnswerFormTable();
  assert.equal(swiftAnswerFormTable.length, 31);
  assert.deepEqual(
    swiftAnswerFormTable.filter(({ question, answerText, isMismatch }) => answerFormMismatch({ question, answerText, sentencePunctuationCharacters }) !== isMismatch),
    [],
  );
});

test("文字は Swift と同じく NFC の書記素で数えて比べ、Swift の空白に当たる文字だけを除く", () => {
  assert.deepEqual(swiftCharactersWithoutWhitespace("か\u3099👍🏽\u3000a\u0085\uFEFF"), ["が", "👍🏽", "a", "\uFEFF"]);
  const isMismatch = (answerText) => answerFormMismatch({ question: formQuestion, answerText, sentencePunctuationCharacters });
  assert.ok(isMismatch("か\u3099か\u3099か\u3099"));
  assert.ok(isMismatch("👍🏽👍🏽👍🏽"));
  assert.equal(isMismatch("👍👍🏽👍"), false);
  assert.ok(isMismatch(formQuestion.text.normalize("NFD")));
  assert.equal(isMismatch("ⒶⒶⒶ"), false);
});

test("要約の正誤の答えは「正しい」「誤り」だけで、ほかの種類の答えは問わない", () => {
  assert.deepEqual(inspectQuestion({ questionKind: "summaryTrueFalse", generated: makeGenerated("summaryTrueFalse", { modelAnswer: "誤り" }), bodyText }), []);
  assert.deepEqual(inspectQuestion({ questionKind: "summaryTrueFalse", generated: makeGenerated("summaryTrueFalse", { modelAnswer: "正" }), bodyText }), [
    "modelAnswer が「正しい」「誤り」でない",
  ]);
});

test("穴埋めは、空欄を答えで埋めた文が本文に無ければ問題にする", () => {
  assert.deepEqual(inspectQuestion({ questionKind: "fillInTheBlank", generated: makeGenerated("fillInTheBlank", { modelAnswer: "蒼い" }), bodyText }), [
    "空欄を答えで埋めた文が本文に無い",
  ]);
});

test("四択は、誤りの選択肢が 3 つでない時と、選択肢が重なる時を問題にする", () => {
  for (const wrongChoices of [[], ["赤", "緑"], ["赤", "緑", "黄", "白"]]) {
    assert.deepEqual(inspectQuestion({ questionKind: "comprehension", generated: makeGenerated("comprehension", { wrongChoices }), bodyText }), [
      "誤りの選択肢が 3 つでない",
    ]);
  }
  assert.deepEqual(inspectQuestion({ questionKind: "comprehension", generated: makeGenerated("comprehension", { wrongChoices: ["青", "緑", "黄"] }), bodyText }), [
    "選択肢が重なる",
  ]);
});

test("四択と記述は疑問文 (「か」「？」で終わる) でなければ問題にし、要約の正誤は平叙文でよい", () => {
  for (const questionText of ["空は何色か。", "空は何色か", "空は何色？", "空は何色?"]) {
    assert.deepEqual(inspectQuestion({ questionKind: "written", generated: makeGenerated("written", { questionText }), bodyText }), [], questionText);
  }
  assert.deepEqual(inspectQuestion({ questionKind: "comprehension", generated: makeGenerated("comprehension", { questionText: "空の色を答えよ。" }), bodyText }), [
    "疑問文で終わっていない",
  ]);
  assert.deepEqual(inspectQuestion({ questionKind: "summaryTrueFalse", generated: makeGenerated("summaryTrueFalse"), bodyText }), []);
});

test("Swift のソースが空の時は、8 文字以上の断片だけをずれとして返し、補間で切れた短い端 (「と書く」) は返さない", () => {
  const mismatches = findPromptMismatches("");
  assert.ok(mismatches.includes("、合っていなければ"));
  assert.ok(!mismatches.includes("と書く"));
  assert.ok(mismatches.every((fragment) => fragment.length >= 8));
});

/** `messages.create` の振る舞いだけを差し替えた client を作る。 */
function makeFakeClient(create) {
  return { messages: { create } };
}
const fakeModel = { name: "fake", inputDollarsPerMillion: 1, outputDollarsPerMillion: 10 };

test("呼び出しが成功した時は、出力の JSON とトークンと費用を返す", async () => {
  const result = await callModel({
    client: makeFakeClient(async () => ({ content: [{ type: "text", text: '{"isCorrect":true}' }], usage: { input_tokens: 1000, output_tokens: 100 }, stop_reason: "end_turn" })),
    model: fakeModel,
    system: "s",
    user: "u",
    schema: {},
    maxTokens: 10,
  });
  assert.deepEqual(result.output, { isCorrect: true });
  assert.equal(result.inputTokens, 1000);
  assert.equal(result.outputTokens, 100);
  assert.equal(result.dollars, (1000 * 1 + 100 * 10) / 1e6);
  assert.equal(result.error, undefined);
});

test("応答が届いて出力の JSON を読めなかった時は、トークンと費用を残して error を返す", async () => {
  const result = await callModel({
    client: makeFakeClient(async () => ({ content: [{ type: "text", text: '{"isCorrect":' }], usage: { input_tokens: 1000, output_tokens: 100 }, stop_reason: "max_tokens" })),
    model: fakeModel,
    system: "s",
    user: "u",
    schema: {},
    maxTokens: 10,
  });
  assert.equal(result.output, undefined);
  assert.equal(result.dollars, (1000 * 1 + 100 * 10) / 1e6);
  assert.match(result.error, /出力の JSON を読めませんでした \(stop_reason max_tokens\)/);
});

test("呼び出しが失敗した時は、費用 0 と error を返す", async () => {
  const result = await callModel({
    client: makeFakeClient(async () => {
      throw new Error("authentication_error");
    }),
    model: fakeModel,
    system: "s",
    user: "u",
    schema: {},
    maxTokens: 10,
  });
  assert.equal(result.dollars, 0);
  assert.match(result.error, /authentication_error/);
});
