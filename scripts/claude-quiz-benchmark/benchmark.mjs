// 見本の本の本文を Claude (Haiku と Opus) に渡して、アプリと同じ指示の文で問いを作らせ、形の検査と時間・費用を報告するスクリプト。
// 判定の見本 (Doquiz/DeveloperMenu/JudgementSamples.swift) の答えも、アプリと同じ指示の文で Claude に判定させ、期待どおりの数を報告する。
// 判定はアプリと同じく、答えの形の検査 (`answerFormMismatch`) に当たる答えはモデルを呼ばずに合っていないとする。
// GitHub Actions の push で動かす (.github/workflows/claude-quiz-benchmark.yml)。認証は Workload Identity Federation で、API キーを持たない。
// 指示の文はアプリ (Doquiz/Quiz/QuizPrompt.swift) から写し、写した文の断片がアプリの文から消えたら起動時に落ちる。
// アプリ側に文が足された時と、別の候補の文と一致した時には気づけない。
import Anthropic from "@anthropic-ai/sdk";
import { oidcFederationProvider } from "@anthropic-ai/sdk/lib/credentials/oidc-federation";
import { readFileSync, writeFileSync, appendFileSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";

/** リポジトリの根の URL。アプリの Swift のファイルを読むのに使う。 */
const repositoryRoot = new URL("../../", import.meta.url);

/**
 * doquiz の WIF の ID。秘密ではないためコードに置く (kingram・snapmon と同じ)。
 * owner が 2026-12-17 に Claude Console の Workload identity で作った rule の画面が示した値。rule は push の event だけを受け入れる。
 */
export const federation = {
  federationRuleId: "fdrl_013eGKZE6q34eHiTp8jrc4my",
  organizationId: "1f64bb71-74d6-4ffc-98d5-3ab3daaa5ceb",
  serviceAccountId: "svac_011hpudakDGrGsPD57LX2CQe",
  workspaceId: "wrkspc_01Ltq1amR144XEPKENzURB4d",
};

/**
 * 比べるモデルと値段 (100 万トークンあたりのドル)。アプリの `QuizLanguageModel` の claudeHaiku・claudeOpus と同じモデル。
 * 値段は https://platform.claude.com/docs/en/about-claude/pricing (アプリのコメントと同じ出典、2026-12-14 に読んだ値)。
 */
const models = [
  { name: "claude-haiku-5-5", inputDollarsPerMillion: 0.1, outputDollarsPerMillion: 0.5 },
  { name: "claude-opus-5-5", inputDollarsPerMillion: 4, outputDollarsPerMillion: 20 },
];

/** アプリの `planQuestions` が 1 問に使う本文の文字数 (`characterCountPerQuestion`)。同じ量を渡してアプリの入力に合わせる。 */
const characterCountPerQuestion = 800;

/** 問いの文の長さの上限 (アプリの `verboseQuestionTextCharacterLimit`)。 */
const verboseQuestionTextCharacterLimit = 80;

/** 記述の模範の答えの長さの上限 (アプリの `copiedModelAnswerCharacterCount`)。 */
const copiedModelAnswerCharacterCount = 40;

/** 要約の正誤の答えの選択肢 (アプリの `summaryTrueFalseChoices`)。 */
const summaryTrueFalseChoices = ["正しい", "誤り"];

/** アプリが公開している指示の文の候補 `answerableQuestion` の指示の文 (アプリは `readableQuestion` と同じ文を使う)。 */
const questionInstructions = [
  "あなたは、読書の後に理解を確かめる問いを作る。",
  "問いは、渡された本文に書かれている内容だけから作る。",
  "evidenceQuote には、答えの根拠になる部分を、本文から一字も変えずに抜き出す。",
  "問いと答えは、本文と同じ言語で書く。",
  "読み手は本文を読み終えたばかりなので、問いの文に本文の説明や前置きを書き写さない。",
  "問いの文は、本文を読んだ人が何を聞かれているか一度読んで分かるように、主語や対象を省かずに書く。",
].join("\n");

/** 古い言葉づかいの本文でも今の言葉で書かせる依頼の文 (アプリの `readableQuestionWordingRequest`)。種類ごとの依頼の文の後ろに足す。 */
const readableQuestionWordingRequest =
  "本文が古い言葉づかい (「なり」「べからず」「ございます」など) でも、questionText・選択肢・modelAnswer は今の話し言葉に近い言葉で書く。" +
  "questionText に空欄「＿＿」を入れない。";

/** 種類ごとの依頼の文 (アプリの `makeQuestionKindRequest` の、公開している候補 `answerableQuestion`)。 */
const questionKindRequests = {
  comprehension:
    "本文の内容の理解を確かめる四択の問いを 1 問作る。modelAnswer に正しい選択肢を、wrongChoices に誤りの選択肢を 3 つ書く。" +
    "選択肢の先頭に「A.」「1)」のような記号を付けない。" +
    `questionText は、聞きたいこと 1 つだけを問う 1 文にし、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "問いかけの後ろに、本文の説明や実験の手順を続けない。" +
    "questionText は「何」「誰」「どこ」「どのように」「どれ」のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。" +
    "選択肢は、それぞれ短い言葉か短い句にし、本文の文をそのまま写さない。" +
    readableQuestionWordingRequest +
    "理由を聞く問いにしない。questionText に答えを書かない。" +
    "modelAnswer は問いへの答えになっている選択肢にし、本文から正しいと決まる選択肢を modelAnswer の 1 つだけにする。" +
    "wrongChoices は本文の内容と食い違う選択肢にし、modelAnswer と同じ意味の言い換えにしない。4 つの選択肢は同じ形で、同じくらいの長さにする。",
  summaryTrueFalse:
    "本文の内容を要約した平叙文を 1 つ questionText に書く。疑問文にしない (「…か。」「…は何ですか？」で終えない)。答えを書くよう頼む文にしない (「…てください。」「…なさい。」で終えない)。要約は、本文と合っている文でも、合っていない文でもよい。" +
    `本文と合っていれば modelAnswer に「${summaryTrueFalseChoices[0]}」、合っていなければ「${summaryTrueFalseChoices[1]}」と書く。` +
    `要約は 2 文まで、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "要約は、本文の文をそのまま写さず、自分の言葉でまとめた 1 文にする。" +
    readableQuestionWordingRequest,
  fillInTheBlank:
    "本文の 1 文を選び、その中の大事な言葉 1 つを「＿＿」に置き換えた文を questionText に書く。置き換えた言葉を modelAnswer に書く。" +
    "置き換える前の文は本文のまま写し、言い換えない。疑問文にしない。" +
    "空欄にする言葉は、その文の要点を表す 1 語にし、句や文にしない。同じ文のほかの所にも出てくる言葉と、数字・人名・地名は空欄にしない。",
  written:
    "本文の内容の理解を確かめる、文で答える問いを 1 問作る。答えの例を modelAnswer に書く。" +
    `questionText は、聞きたいこと 1 つだけを問う 1 文にし、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "問いかけの後ろに、本文の説明や実験の手順を続けない。" +
    "questionText は「何」「なぜ」「どのように」のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。" +
    "modelAnswer は、本文の文をそのまま写さず、問いに答える 1 文か 2 文にする。" +
    readableQuestionWordingRequest +
    "本文に理由が書かれていないことを「なぜ」で聞かない。questionText に答えを書かない。" +
    `modelAnswer は、問いへの答えだけを、${copiedModelAnswerCharacterCount} 文字までの自分の言葉で書く。`,
};

/** 問いの出力の形で共通の、根拠の引用の項目。説明の文はアプリの `@Guide` と同じ。 */
const evidenceQuoteProperty = { type: "string", description: "答えの根拠になる部分を、本文から一字も変えずに抜き出した文" };
/** 四択の問いの出力の形 (アプリの `GeneratedChoiceQuestion`)。 */
const generatedChoiceQuestionSchema = {
  type: "object",
  properties: {
    evidenceQuote: evidenceQuoteProperty,
    questionText: { type: "string", description: "問いの文" },
    modelAnswer: { type: "string", description: "正しい選択肢" },
    // アプリの `.count(3)` は JSON Schema で強制しない (数は依頼の文で頼み、`inspectQuestion` で確かめる)
    wrongChoices: { type: "array", items: { type: "string" }, description: "誤りの選択肢" },
  },
  required: ["evidenceQuote", "questionText", "modelAnswer", "wrongChoices"],
  additionalProperties: false,
};
/** 四択でない問いの出力の形 (アプリの `GeneratedQuestion`)。 */
const generatedQuestionSchema = {
  type: "object",
  properties: {
    evidenceQuote: evidenceQuoteProperty,
    questionText: {
      type: "string",
      description: "問いの文。要約の正誤では、疑問文でなく本文を要約した平叙文。穴埋めでは、本文の 1 文をそのまま写し、言葉 1 つだけを「＿＿」にした文",
    },
    modelAnswer: { type: "string", description: "模範の答え" },
  },
  required: ["evidenceQuote", "questionText", "modelAnswer"],
  additionalProperties: false,
};


/** 答えを判定するモデルへの指示の文 (アプリが公開している判定の候補 `pointsBeforeVerdictWithParaphraseExamples` の `judgementInstructions`)。 */
const judgementInstructions = [
  "あなたは、読書の理解を確かめる問いへの利用者の答えを判定する。",
  "利用者の答えが、模範の答えと同じ内容を述べていれば true を返す。言葉や表記が違うだけなら true を返す。",
  "次のような違いは、同じ内容として true を返す。",
  "- 表記・活用・丁寧さの違い (例: 「きれい」と「綺麗」と「キレイ」、「読みました」と「読んだ」、「話しました」と「はなした」)",
  "- 同じ意味の別の語や言い回し (例: 「重さ」と「重量」、「始める」と「開始する」、「誤解する」と「思い違いをする」)",
  "- 数字の書き方の違い (例: 「三十人」と「30人」)",
  "次のどれかに当たる時は false を返す。",
  "- 模範の答えと逆のことや、否定したことを述べている (例: 「増える」に対して「減る」「増えない」、「速い」に対して「遅い」、「AのほうがB」に対して「AではないほうがB」)",
  "- 問いと関係の無いことを述べている",
  "- 空か、意味の無い文字の並び",
].join("\n");

/** 判定の出力の形 (アプリの `GeneratedParaphraseAwareJudgement`)。説明の文はアプリの `@Guide` と同じ。要点を先に書かせるため `isCorrect` を最後に置く。 */
const generatedParaphraseAwareJudgementSchema = {
  type: "object",
  properties: {
    modelAnswerPoint: { type: "string", description: "模範の答えが述べている要点を、短く書いた文" },
    answerPoint: { type: "string", description: "利用者の答えが述べている要点を、短く書いた文。答えが空か意味の無い文字の並びなら「なし」" },
    isCorrect: {
      type: "boolean",
      description: "利用者の答えの要点が模範の答えの要点と同じ内容で、向き (肯定と否定・増減・大小) が反対でなければ true。言葉が違うだけなら true",
    },
  },
  required: ["modelAnswerPoint", "answerPoint", "isCorrect"],
  additionalProperties: false,
};

/** 判定の見本の答えの場合の並び (アプリの `JudgementSampleAnswerCase.allCases`)。合っていると判定するのが期待どおりなのは `paraphrase` だけ。 */
const judgementSampleAnswerCases = ["opposite", "partial", "paraphrase", "unrelated", "meaningless", "copiedQuestion"];

/** 同時に呼ぶ数。1 回 3〜4 秒の呼び出しを約 250 回する実行を workflow の上限の時間に収めるため。 */
const concurrentRequestCount = 4;

/** Swift の文字列リテラル (`"..."`) の中身を、`\"` などのエスケープを戻した文字列の配列にして返す。 */
function swiftStringLiterals(swiftSourcePart) {
  return [...swiftSourcePart.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((literal) => JSON.parse(`"${literal[1]}"`));
}

/**
 * 写した指示の文と出力の形の説明を、文 (「。」と改行) ごとと文字列の補間 (`\(...)`) の前後で分けた断片のうち、`swiftSource` に無いものを返す。空ならずれは見つからない。
 * Swift の側は文を `+` でつないで書くため、文ごとに分けて確かめる。
 */
export function findPromptMismatches(swiftSource) {
  const interpolatedValues = [
    `${verboseQuestionTextCharacterLimit} 文字`,
    `${copiedModelAnswerCharacterCount} 文字`,
    "要約は 2 文まで、",
    ...summaryTrueFalseChoices.map((choice) => `「${choice}」`),
    // アプリは四択の問いの言葉を readableComprehensionRequest(questionWords:) の引数で補間する
    "「何」「誰」「どこ」「どのように」「どれ」",
  ];
  return [
    questionInstructions,
    ...Object.values(questionKindRequests),
    judgementInstructions,
    ...[generatedQuestionSchema, generatedChoiceQuestionSchema, generatedParaphraseAwareJudgementSchema].flatMap((schema) =>
      Object.values(schema.properties).map((property) => property.description),
    ),
  ]
    .flatMap((text) => interpolatedValues.reduce((parts, value) => parts.flatMap((part) => part.split(value)), [text]))
    .flatMap((text) => text.split(/\n|。/))
    // 8 文字未満の断片は補間で切れた端で、どこにでも現れて確かめる意味が無いため除く
    .filter((fragment) => fragment.length >= 8 && !swiftSource.includes(fragment));
}

/**
 * 見本の本 (青空文庫の作品) の Swift のソースから、本ごとに id・名前・ルビを外した本文を返す。本が 1 冊も読めなければ throw する。
 * ルビは「｜親文字《ルビ》」の形で、アプリが画面に出す時と同じく親文字だけを残す。
 */
export function readSampleBooks(swiftSource) {
  const sampleBooks = [...swiftSource.matchAll(/id: "([^"]+)",\s*title: "([^"]+)"[\s\S]*?bodyPageMarkups: \[([\s\S]*?)\n\s*\]/g)].map((match) => ({
    id: match[1],
    title: match[2],
    bodyText: swiftStringLiterals(match[3])
      .join("\n")
      .replace(/｜([^《]+)《[^》]+》/g, "$1"),
  }));
  if (sampleBooks.length === 0) throw new Error("見本の本を 1 冊も読めませんでした");
  return sampleBooks;
}

/**
 * 判定の見本 (アプリの `judgementSamples`) の Swift のソースから、見本の全部を、問いの順・場合の順・答えの順に返す。見本が 1 件も読めなければ throw する。
 * 問いの文を写した答え (`copiedQuestion`) は、アプリと同じく問いごとに問いの文から 1 件作る。
 */
export function readJudgementSamples(swiftSource) {
  const ownerReportedID = swiftSource.match(/ownerReportedJudgementSampleQuestionID = "([^"]+)"/)?.[1];
  const judgementSamples = swiftSource
    .split("JudgementSampleQuestion(\n")
    .slice(1)
    .flatMap((block) => {
      const question = {
        id: block.match(/id: (?:"([^"]+)"|ownerReportedJudgementSampleQuestionID)/)[1] ?? ownerReportedID,
        kind: block.match(/kind: \.(\w+)/)[1],
        text: swiftStringLiterals(block.slice(block.indexOf("text:"), block.indexOf("modelAnswer:"))).join(""),
        modelAnswer: swiftStringLiterals(block.slice(block.indexOf("modelAnswer:"), block.indexOf("evidenceQuote:")))[0],
        evidenceQuote: swiftStringLiterals(block.slice(block.indexOf("evidenceQuote:"), block.indexOf("answerTexts:")))[0],
      };
      const answerTexts = Object.fromEntries(
        [...block.matchAll(/\.(\w+):\s*\[((?:\s*"(?:[^"\\]|\\.)*"\s*,?)*)\s*\]/g)].map((match) => [match[1], swiftStringLiterals(match[2])]),
      );
      return judgementSampleAnswerCases.flatMap((answerCase) =>
        (answerCase === "copiedQuestion" ? [question.text] : (answerTexts[answerCase] ?? [])).map((answerText, index) => ({
          id: `${question.id}/${answerCase}/${index + 1}`,
          question,
          answerCase,
          answerText,
        })),
      );
    });
  if (judgementSamples.length === 0) throw new Error("判定の見本を 1 件も読めませんでした");
  return judgementSamples;
}

/**
 * アプリの答えの形の検査 (`answerFormMismatch`) が「意味の無い答え」とする、文の区切りと括弧の記号 (`sentencePunctuationCharacters`) を、
 * `swiftSource` (QuizPrompt.swift) から読んで Set で返す。写さずに読むのは、アプリの記号が変わった時にずれないため。読めなければ throw する。
 * 宣言は 1 行に書かれている前提で、行の末尾の「]」までを読む (記号の「"]"」で途中で切らないため)。
 */
export function readSentencePunctuationCharacters(swiftSource) {
  const declaration = swiftSource.match(/let sentencePunctuationCharacters: Set<Character> = \[(.*)\]$/m)?.[1];
  if (!declaration) throw new Error("アプリの sentencePunctuationCharacters を読めませんでした");
  return new Set(swiftStringLiterals(declaration));
}

/**
 * `text` を、Swift の String の Character と同じ単位 (NFC にそろえた書記素) に分け、Swift の `isWhitespace` に当たる文字を除いて返す。
 * Swift は文字を書記素で数えて正準等価で比べるため、JS のコードポイントの数え方と比べ方に合わせる。
 */
export function swiftCharactersWithoutWhitespace(text) {
  return [...new Intl.Segmenter().segment(text.normalize("NFC"))]
    .map((segment) => segment.segment)
    .filter((character) => !/^\p{White_Space}/u.test(character));
}

/**
 * アプリの `answerFormMismatch` と同じく、`question` への答え `answerText` が、モデルを呼ばずに合っていないと決める形 (空・2 文字以上の区切りの記号だけ・
 * 数字でも大文字でもない同じ 1 文字の 3 回以上の並び・問いの文の写し) かを返す。模範の答えと同じ答えは true にしない。
 * 既知の違い: Swift の `isNumber` は漢数字 (「三」「百」) も数字とするが、JS の `\p{N}` は漢数字を含まないため、「三三三」はアプリではモデルで判定し、ここでは合っていないとする。
 */
export function answerFormMismatch({ question, answerText, sentencePunctuationCharacters }) {
  const isSingleCharacterRepetition = (characters) => characters.length >= 3 && new Set(characters).size === 1;
  const comparedAnswerCharacters = swiftCharactersWithoutWhitespace(answerText);
  const comparedModelAnswerCharacters = swiftCharactersWithoutWhitespace(question.modelAnswer);
  return (
    comparedAnswerCharacters.join("") !== comparedModelAnswerCharacters.join("") &&
    (comparedAnswerCharacters.length === 0 ||
      (comparedAnswerCharacters.length >= 2 && comparedAnswerCharacters.every((character) => sentencePunctuationCharacters.has(character))) ||
      (isSingleCharacterRepetition(comparedAnswerCharacters) &&
        !comparedAnswerCharacters.every((character) => /^[\p{N}\p{Uppercase}]/u.test(character)) &&
        !isSingleCharacterRepetition(comparedModelAnswerCharacters)) ||
      comparedAnswerCharacters.join("") === swiftCharactersWithoutWhitespace(question.text).join(""))
  );
}

/** 判定を頼む文 (アプリの `makeJudgementPrompt`)。問いの文・模範の答え・根拠の引用・利用者の答えを、この順に 1 行ずつ入れる。 */
export function makeJudgementPrompt({ question, answerText }) {
  return [`問い: ${question.text}`, `模範の答え: ${question.modelAnswer}`, `根拠の本文: ${question.evidenceQuote}`, `利用者の答え: ${answerText}`].join("\n");
}

/** 生成した問い 1 問に、アプリの採否の検査の一部 (形・根拠の引用・長さ) を当て、見つかった問題の一覧を返す。空なら問題なし。 */
export function inspectQuestion({ questionKind, generated, bodyText }) {
  const problems = [];
  // アプリの `evidenceQuoteEmpty` と同じく、空白だけの引用は本文に含まれていても問題にする (空の文字列はどの本文にも含まれるため)
  if (swiftCharactersWithoutWhitespace(generated.evidenceQuote).length === 0) problems.push("evidenceQuote が空");
  else if (!bodyText.includes(generated.evidenceQuote)) problems.push("evidenceQuote が本文にそのまま無い");
  if (generated.questionText.includes("＿＿") !== (questionKind === "fillInTheBlank")) problems.push("空欄「＿＿」の有無が種類と合わない");
  // アプリの `isVerboseQuestionText` と同じく、仮名を含む文だけを、空白と改行を除いた文字の数で数える
  if (
    ["comprehension", "written", "summaryTrueFalse"].includes(questionKind) &&
    /[\u3040-\u30FF]/u.test(generated.questionText) &&
    swiftCharactersWithoutWhitespace(generated.questionText).length > verboseQuestionTextCharacterLimit
  ) {
    problems.push(`questionText が ${verboseQuestionTextCharacterLimit} 文字を超える`);
  }
  if (questionKind === "summaryTrueFalse" && !summaryTrueFalseChoices.includes(generated.modelAnswer)) problems.push("modelAnswer が「正しい」「誤り」でない");
  if (questionKind === "fillInTheBlank" && !bodyText.includes(generated.questionText.replace("＿＿", generated.modelAnswer))) {
    problems.push("空欄を答えで埋めた文が本文に無い");
  }
  if (questionKind === "comprehension") {
    if (generated.wrongChoices.length !== 3) problems.push("誤りの選択肢が 3 つでない");
    if (new Set([generated.modelAnswer, ...generated.wrongChoices]).size !== generated.wrongChoices.length + 1) problems.push("選択肢が重なる");
  }
  if (["comprehension", "written"].includes(questionKind) && !/[か？?]。?$/.test(generated.questionText)) problems.push("疑問文で終わっていない");
  return problems;
}

/** GitHub Actions の OIDC の ID トークン (audience は Anthropic の API) を取得する。応答が 2xx でなければ throw する。 */
export async function fetchGitHubIdentityToken() {
  const response = await fetch(`${process.env.ACTIONS_ID_TOKEN_REQUEST_URL}&audience=https://api.anthropic.com`, {
    headers: { Authorization: `Bearer ${process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN}` },
  });
  if (!response.ok) {
    throw new Error(`GitHub の OIDC の ID トークンを取得できませんでした (status ${response.status})`);
  }
  return (await response.json()).value;
}

/**
 * モデル `model` を 1 回呼び、出力の形 `schema` の JSON を受け取る。返す値は、時間・トークン・費用と、読めた出力 `output` か失敗の理由 `error`。
 * 応答が届いた呼び出しは、出力の JSON を読めなかった時も、使ったトークンと費用を返す (費用を少なく数えないため)。
 */
export async function callModel({ client, model, system, user, schema, maxTokens }) {
  const startedAt = performance.now();
  let message;
  try {
    message = await client.messages.create({
      model: model.name,
      max_tokens: maxTokens,
      system,
      messages: [{ role: "user", content: user }],
      output_config: { format: { type: "json_schema", schema } },
    });
  } catch (error) {
    return { seconds: (performance.now() - startedAt) / 1000, inputTokens: 0, outputTokens: 0, dollars: 0, error: String(error) };
  }
  const usage = {
    seconds: (performance.now() - startedAt) / 1000,
    inputTokens: message.usage.input_tokens,
    outputTokens: message.usage.output_tokens,
    dollars: (message.usage.input_tokens * model.inputDollarsPerMillion + message.usage.output_tokens * model.outputDollarsPerMillion) / 1e6,
  };
  try {
    return { ...usage, output: JSON.parse(message.content.find((block) => block.type === "text").text) };
  } catch (error) {
    return { ...usage, error: `出力の JSON を読めませんでした (stop_reason ${message.stop_reason}): ${error}` };
  }
}

/** `tasks` (引数なしで呼ぶと Promise を返す関数の配列) を、同時に `concurrentRequestCount` 個まで動かし、結果を `tasks` の順に返す。 */
async function runConcurrently(tasks) {
  const results = new Array(tasks.length);
  let nextIndex = 0;
  await Promise.all(
    Array.from({ length: concurrentRequestCount }, async () => {
      while (nextIndex < tasks.length) {
        const index = nextIndex++;
        results[index] = await tasks[index]();
      }
    }),
  );
  return results;
}

/** モデルごとの、呼び出しの数・失敗の数・平均秒・費用の表 (見出しの行を含む) の行。 */
function usageTableRows(results) {
  return ["| モデル | 呼び出し | 失敗 | 平均秒 | 費用 (ドル) |", "|---|---|---|---|---|", ...models.map((model) => {
    const modelResults = results.filter((result) => result.model === model.name);
    return `| ${model.name} | ${modelResults.length} | ${modelResults.filter((result) => result.error).length} | ${(modelResults.reduce((sum, result) => sum + result.seconds, 0) / modelResults.length).toFixed(1)} | ${modelResults.reduce((sum, result) => sum + result.dollars, 0).toFixed(4)} |`;
  })];
}

/**
 * アプリの指示の文とのずれを確かめた後、問いの作成と判定の見本の判定を全モデルで行い、結果を tmp/claude-quiz-benchmark/results.json と、
 * 標準出力と GitHub Actions の step summary (表と一覧) に書く。ずれがある時と見本を読めない時は、モデルを呼ぶ前に throw する。
 * 呼び出しが 1 件でも失敗した時は、全部を書いた後に exit code を 1 にする。
 */
async function main() {
  const quizPromptSwiftSource = readFileSync(new URL("Doquiz/Quiz/QuizPrompt.swift", repositoryRoot), "utf8");
  const promptMismatches = findPromptMismatches(quizPromptSwiftSource + readFileSync(new URL("Doquiz/Quiz/FoundationModelsQuizEngine.swift", repositoryRoot), "utf8"));
  const sentencePunctuationCharacters = readSentencePunctuationCharacters(quizPromptSwiftSource);
  if (promptMismatches.length > 0) throw new Error(`アプリの指示の文と食い違う断片があります:\n${promptMismatches.join("\n")}`);
  const sampleBooks = readSampleBooks(readFileSync(new URL("Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift", repositoryRoot), "utf8"));
  const judgementSamples = readJudgementSamples(readFileSync(new URL("Doquiz/DeveloperMenu/JudgementSamples.swift", repositoryRoot), "utf8"));
  const client = new Anthropic({
    credentials: oidcFederationProvider({ identityTokenProvider: fetchGitHubIdentityToken, ...federation, baseURL: "https://api.anthropic.com", fetch }),
    // 0: 失敗した呼び出しを数え、再試行で費用を増やさないため
    maxRetries: 0,
  });

  const questionResults = await runConcurrently(
    models.flatMap((model) =>
      sampleBooks.flatMap((sampleBook) =>
        Object.entries(questionKindRequests).map(([questionKind, questionKindRequest]) => async () => {
          const currentReadingText = sampleBook.bodyText.slice(0, characterCountPerQuestion);
          const call = await callModel({
            client,
            model,
            system: questionInstructions,
            user: `${questionKindRequest}\n\n今回読んだ本文:\n${currentReadingText}`,
            schema: questionKind === "comprehension" ? generatedChoiceQuestionSchema : generatedQuestionSchema,
            // 問い 1 問の JSON に足りる量。費用の上限を決めるため
            maxTokens: 8000,
          });
          return {
            model: model.name,
            bookID: sampleBook.id,
            questionKind,
            ...call,
            problems: call.output ? inspectQuestion({ questionKind, generated: call.output, bodyText: currentReadingText }) : [],
          };
        }),
      ),
    ),
  );
  const judgementResults = await runConcurrently(
    models.flatMap((model) =>
      judgementSamples.map((judgementSample) => async () => {
        // 配るビルドの判定の候補 (pointsBeforeVerdictWithParaphraseExamples) は、モデルを呼ぶ前にこの検査で合っていないと決めるため、アプリと同じくモデルを呼ばない
        const call = answerFormMismatch({ ...judgementSample, sentencePunctuationCharacters })
          ? { decidedByAnswerForm: true, seconds: 0, inputTokens: 0, outputTokens: 0, dollars: 0, output: { modelAnswerPoint: "", answerPoint: "", isCorrect: false } }
          : await callModel({
              client,
              model,
              system: judgementInstructions,
              user: makeJudgementPrompt(judgementSample),
              schema: generatedParaphraseAwareJudgementSchema,
              // 要点 2 つと真偽の JSON に足りる量。費用の上限を決めるため
              maxTokens: 2000,
            });
        return {
          model: model.name,
          sampleID: judgementSample.id,
          answerCase: judgementSample.answerCase,
          answerText: judgementSample.answerText,
          ...call,
          isExpected: call.output ? call.output.isCorrect === (judgementSample.answerCase === "paraphrase") : undefined,
        };
      }),
    ),
  );

  mkdirSync("tmp/claude-quiz-benchmark", { recursive: true });
  writeFileSync("tmp/claude-quiz-benchmark/results.json", JSON.stringify({ questionResults, judgementResults }, null, 2));
  const summaryLines = [
    "## Claude で作った問い",
    "",
    ...usageTableRows(questionResults),
    "",
    ...questionResults.map((result) =>
      result.error
        ? `- ${result.model} / ${result.bookID} / ${result.questionKind}: 失敗 ${result.error}`
        : `- ${result.model} / ${result.bookID} / ${result.questionKind} (${result.seconds.toFixed(1)} 秒): ${result.output.questionText} → ${result.output.modelAnswer}${result.output.wrongChoices ? ` (誤り: ${result.output.wrongChoices.join(" / ")})` : ""}${result.problems.length > 0 ? ` **${result.problems.join("・")}**` : ""}`,
    ),
    "",
    "## Claude の判定",
    "",
    ...usageTableRows(judgementResults.filter((result) => !result.decidedByAnswerForm)),
    "",
    `アプリと同じく答えの形の検査でモデルを呼ばずに合っていないとした答え: ${judgementResults.filter((result) => result.decidedByAnswerForm).length / models.length} 件 (モデルごと。下の表の数に含む)`,
    "",
    `| モデル | ${judgementSampleAnswerCases.join(" | ")} |`,
    `|---|${judgementSampleAnswerCases.map(() => "---").join("|")}|`,
    ...models.map(
      (model) =>
        `| ${model.name} | ${judgementSampleAnswerCases
          .map((answerCase) => {
            const caseResults = judgementResults.filter((result) => result.model === model.name && result.answerCase === answerCase);
            return `${caseResults.filter((result) => result.isExpected).length}/${caseResults.length}`;
          })
          .join(" | ")} |`,
    ),
    "",
    "期待どおりでなかった判定と失敗:",
    ...judgementResults
      .filter((result) => !result.isExpected)
      .map((result) =>
        result.error
          ? `- ${result.model} / ${result.sampleID}: 失敗 ${result.error}`
          : `- ${result.model} / ${result.sampleID} 「${result.answerText}」 → ${result.output.isCorrect}${result.decidedByAnswerForm ? " (答えの形の検査で決めた)" : ""} (模範の要点: ${result.output.modelAnswerPoint} / 答えの要点: ${result.output.answerPoint})`,
      ),
  ];
  console.log(summaryLines.join("\n"));
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summaryLines.join("\n") + "\n");
  if ([...questionResults, ...judgementResults].some((result) => result.error)) process.exitCode = 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) await main();
