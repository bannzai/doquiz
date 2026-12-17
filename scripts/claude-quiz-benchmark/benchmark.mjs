// 見本の本の本文を Claude (Haiku と Opus) に渡して、アプリと同じ指示の文で問いを作らせ、形の検査と時間・費用を報告するスクリプト。
// GitHub Actions の push で動かす (.github/workflows/claude-quiz-benchmark.yml)。認証は Workload Identity Federation で、API キーを持たない。
// 指示の文はアプリ (Doquiz/Quiz/QuizPrompt.swift) から写し、写した文がアプリの文に残っているかを起動時に確かめる (アプリの文が変わったら落ちる)。
import Anthropic from "@anthropic-ai/sdk";
import { oidcFederationProvider } from "@anthropic-ai/sdk/lib/credentials/oidc-federation";
import { readFileSync, writeFileSync, appendFileSync, mkdirSync } from "node:fs";

const repositoryRoot = new URL("../../", import.meta.url);

/**
 * doquiz の WIF の ID。秘密ではないためコードに置く (kingram・snapmon と同じ)。
 * owner が 2026-12-17 に Claude Console の Workload identity で作った rule の画面が示した値。rule は push の event だけを受け入れる。
 */
const federation = {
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

/** 要約の正誤の答えの選択肢 (アプリの `summaryTrueFalseChoices`)。 */
const summaryTrueFalseChoices = ["正しい", "誤り"];

/** アプリが公開している指示の文の候補 `readableQuestion` の指示の文。 */
const questionInstructions = [
  "あなたは、読書の後に理解を確かめる問いを作る。",
  "問いは、渡された本文に書かれている内容だけから作る。",
  "evidenceQuote には、答えの根拠になる部分を、本文から一字も変えずに抜き出す。",
  "問いと答えは、本文と同じ言語で書く。",
  "読み手は本文を読み終えたばかりなので、問いの文に本文の説明や前置きを書き写さない。",
  "問いの文は、本文を読んだ人が何を聞かれているか一度読んで分かるように、主語や対象を省かずに書く。",
].join("\n");

const readableQuestionWordingRequest =
  "本文が古い言葉づかい (「なり」「べからず」「ございます」など) でも、questionText・選択肢・modelAnswer は今の話し言葉に近い言葉で書く。" +
  "questionText に空欄「＿＿」を入れない。";

/** 種類ごとの依頼の文 (アプリの `makeQuestionKindRequest` の `readableQuestion`)。 */
const questionKindRequests = {
  comprehension:
    "本文の内容の理解を確かめる四択の問いを 1 問作る。modelAnswer に正しい選択肢を、wrongChoices に誤りの選択肢を 3 つ書く。" +
    "選択肢の先頭に「A.」「1)」のような記号を付けない。" +
    `questionText は、聞きたいこと 1 つだけを問う 1 文にし、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "問いかけの後ろに、本文の説明や実験の手順を続けない。" +
    "questionText は「何」「なぜ」「どのように」「どれ」のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。" +
    "選択肢は、それぞれ短い言葉か短い句にし、本文の文をそのまま写さない。" +
    readableQuestionWordingRequest,
  summaryTrueFalse:
    "本文の内容を要約した平叙文を 1 つ questionText に書く。疑問文にしない (「…か。」「…は何ですか？」で終えない)。答えを書くよう頼む文にしない (「…てください。」「…なさい。」で終えない)。要約は、本文と合っている文でも、合っていない文でもよい。" +
    `本文と合っていれば modelAnswer に「${summaryTrueFalseChoices[0]}」、合っていなければ「${summaryTrueFalseChoices[1]}」と書く。` +
    `要約は 2 文まで、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "要約は、本文の文をそのまま写さず、自分の言葉でまとめた 1 文にする。" +
    readableQuestionWordingRequest,
  fillInTheBlank:
    "本文の 1 文を選び、その中の大事な言葉 1 つを「＿＿」に置き換えた文を questionText に書く。置き換えた言葉を modelAnswer に書く。" +
    "置き換える前の文は本文のまま写し、言い換えない。疑問文にしない。",
  written:
    "本文の内容の理解を確かめる、文で答える問いを 1 問作る。答えの例を modelAnswer に書く。" +
    `questionText は、聞きたいこと 1 つだけを問う 1 文にし、${verboseQuestionTextCharacterLimit} 文字までにする。` +
    "問いかけの後ろに、本文の説明や実験の手順を続けない。" +
    "questionText は「何」「なぜ」「どのように」のような問いの言葉を使い、「か。」で終わる疑問文にする。本文の文を言い換えただけの文にしない。" +
    "modelAnswer は、本文の文をそのまま写さず、問いに答える 1 文か 2 文にする。" +
    readableQuestionWordingRequest,
};

/** モデルの出力の形 (アプリの `GeneratedChoiceQuestion` と `GeneratedQuestion`)。説明の文はアプリの `@Guide` と同じ。 */
const evidenceQuoteProperty = { type: "string", description: "答えの根拠になる部分を、本文から一字も変えずに抜き出した文" };
const generatedChoiceQuestionSchema = {
  type: "object",
  properties: {
    evidenceQuote: evidenceQuoteProperty,
    questionText: { type: "string", description: "問いの文" },
    modelAnswer: { type: "string", description: "正しい選択肢" },
    wrongChoices: { type: "array", items: { type: "string" }, description: "誤りの選択肢 (3 つ)" },
  },
  required: ["evidenceQuote", "questionText", "modelAnswer", "wrongChoices"],
  additionalProperties: false,
};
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

/**
 * 写した指示の文の断片が、アプリの Swift のファイルに残っているかを確かめる。残っていない断片があれば throw する。
 * Swift の側は文を `+` でつないで書くため、文 (「。」) ごとに分け、文字列の補間 (`\(...)`) を含む文は補間の前後で分けて確かめる。
 */
function assertPromptsMatchApp() {
  const swiftSource =
    readFileSync(new URL("Doquiz/Quiz/QuizPrompt.swift", repositoryRoot), "utf8") +
    readFileSync(new URL("Doquiz/Quiz/FoundationModelsQuizEngine.swift", repositoryRoot), "utf8");
  const interpolatedValues = [
    `${verboseQuestionTextCharacterLimit} 文字`,
    "要約は 2 文まで、",
    ...summaryTrueFalseChoices.map((choice) => `「${choice}」`),
  ];
  const missingFragments = [questionInstructions, ...Object.values(questionKindRequests), generatedQuestionSchema.properties.questionText.description, evidenceQuoteProperty.description]
    .flatMap((text) => interpolatedValues.reduce((parts, value) => parts.flatMap((part) => part.split(value)), [text]))
    .flatMap((text) => text.split(/\n|。/))
    // 8 文字未満の断片は補間で切れた端で、どこにでも現れて確かめる意味が無いため除く
    .filter((fragment) => fragment.length >= 8 && !swiftSource.includes(fragment));
  if (missingFragments.length > 0) {
    throw new Error(`アプリの指示の文と食い違う断片があります:\n${missingFragments.join("\n")}`);
  }
}

/**
 * 見本の本 (青空文庫の作品) を Swift のファイルから読み、本ごとに id・名前・ルビを外した本文を返す。
 * ルビは「｜親文字《ルビ》」の形で、アプリが画面に出す時と同じく親文字だけを残す。
 */
function readSampleBooks() {
  const swiftSource = readFileSync(new URL("Doquiz/DeveloperMenu/SampleReadingAozoraBooks.swift", repositoryRoot), "utf8");
  return [...swiftSource.matchAll(/id: "([^"]+)",\s*title: "([^"]+)"[\s\S]*?bodyPageMarkups: \[([\s\S]*?)\n\s*\]/g)].map((match) => ({
    id: match[1],
    title: match[2],
    bodyText: [...match[3].matchAll(/"((?:[^"\\]|\\.)*)"/g)]
      .map((literal) => JSON.parse(`"${literal[1]}"`))
      .join("\n")
      .replace(/｜([^《]+)《[^》]+》/g, "$1"),
  }));
}

/** GitHub Actions の OIDC の ID トークン (audience は Anthropic の API) を取得する。応答が 2xx でなければ throw する。 */
async function fetchGitHubIdentityToken() {
  const response = await fetch(`${process.env.ACTIONS_ID_TOKEN_REQUEST_URL}&audience=https://api.anthropic.com`, {
    headers: { Authorization: `Bearer ${process.env.ACTIONS_ID_TOKEN_REQUEST_TOKEN}` },
  });
  if (!response.ok) {
    throw new Error(`GitHub の OIDC の ID トークンを取得できませんでした (status ${response.status})`);
  }
  return (await response.json()).value;
}

/** 生成した問い 1 問に、アプリの採否の検査の一部 (形・根拠の引用・長さ) を当て、見つかった問題の一覧を返す。空なら問題なし。 */
function inspectQuestion({ questionKind, generated, bodyText }) {
  const problems = [];
  if (!bodyText.includes(generated.evidenceQuote)) problems.push("evidenceQuote が本文にそのまま無い");
  if (generated.questionText.includes("＿＿") !== (questionKind === "fillInTheBlank")) problems.push("空欄「＿＿」の有無が種類と合わない");
  if (["comprehension", "written", "summaryTrueFalse"].includes(questionKind) && [...generated.questionText].length > verboseQuestionTextCharacterLimit) {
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

assertPromptsMatchApp();
const client = new Anthropic({
  credentials: oidcFederationProvider({ identityTokenProvider: fetchGitHubIdentityToken, ...federation, baseURL: "https://api.anthropic.com", fetch }),
  // 0: 失敗した呼び出しを数え、再試行で費用を増やさないため
  maxRetries: 0,
});
const sampleBooks = readSampleBooks();
const results = [];
for (const model of models) {
  for (const sampleBook of sampleBooks) {
    const currentReadingText = sampleBook.bodyText.slice(0, characterCountPerQuestion);
    for (const [questionKind, questionKindRequest] of Object.entries(questionKindRequests)) {
      const startedAt = performance.now();
      try {
        const message = await client.messages.create({
          model: model.name,
          // 問い 1 問の JSON と考える分に足りる量。費用の上限を決めるため
          max_tokens: 8000,
          system: questionInstructions,
          messages: [{ role: "user", content: `${questionKindRequest}\n\n今回読んだ本文:\n${currentReadingText}` }],
          output_config: {
            format: { type: "json_schema", schema: questionKind === "comprehension" ? generatedChoiceQuestionSchema : generatedQuestionSchema },
          },
        });
        const generated = JSON.parse(message.content.find((block) => block.type === "text").text);
        results.push({
          model: model.name,
          bookID: sampleBook.id,
          questionKind,
          seconds: (performance.now() - startedAt) / 1000,
          inputTokens: message.usage.input_tokens,
          outputTokens: message.usage.output_tokens,
          dollars: (message.usage.input_tokens * model.inputDollarsPerMillion + message.usage.output_tokens * model.outputDollarsPerMillion) / 1e6,
          generated,
          problems: inspectQuestion({ questionKind, generated, bodyText: currentReadingText }),
        });
      } catch (error) {
        results.push({ model: model.name, bookID: sampleBook.id, questionKind, seconds: (performance.now() - startedAt) / 1000, error: String(error) });
      }
    }
  }
}

mkdirSync("tmp/claude-quiz-benchmark", { recursive: true });
writeFileSync("tmp/claude-quiz-benchmark/results.json", JSON.stringify(results, null, 2));
const summaryLines = [
  "## Claude で作った問い",
  "",
  "| モデル | 呼び出し | 失敗 | 問題のある問い | 平均秒 | 費用 (ドル) |",
  "|---|---|---|---|---|---|",
  ...models.map((model) => {
    const modelResults = results.filter((result) => result.model === model.name);
    const succeeded = modelResults.filter((result) => !result.error);
    return `| ${model.name} | ${modelResults.length} | ${modelResults.length - succeeded.length} | ${succeeded.filter((result) => result.problems.length > 0).length} | ${(modelResults.reduce((sum, result) => sum + result.seconds, 0) / modelResults.length).toFixed(1)} | ${succeeded.reduce((sum, result) => sum + result.dollars, 0).toFixed(4)} |`;
  }),
  "",
  ...results.map((result) =>
    result.error
      ? `- ${result.model} / ${result.bookID} / ${result.questionKind}: 失敗 ${result.error}`
      : `- ${result.model} / ${result.bookID} / ${result.questionKind} (${result.seconds.toFixed(1)} 秒): ${result.generated.questionText} → ${result.generated.modelAnswer}${result.generated.wrongChoices ? ` (誤り: ${result.generated.wrongChoices.join(" / ")})` : ""}${result.problems.length > 0 ? ` **${result.problems.join("・")}**` : ""}`,
  ),
];
console.log(summaryLines.join("\n"));
if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, summaryLines.join("\n") + "\n");
if (results.some((result) => result.error)) process.exitCode = 1;

