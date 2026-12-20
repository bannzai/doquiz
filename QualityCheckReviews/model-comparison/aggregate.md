比べた読書: 55 回 (6 つのモデルの全部が作り終えた読書)

| モデル | 読んだ問い | 悪い問いの割合 (重み付け) | 四択 | 穴埋め | 記述 | 要約の正誤 | 利用者に出る問いが残る割合 | 安全の検査で失敗 | 1 問あたりの時間 | 1 問あたりの費用 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| onDevice | 231 | 58.9% | 83.9% | 15.8% | 63.9% | 44.9% | 47.5% (231/486) | 72 | 5.8 秒 | 0 円 (従量課金でない) |
| privateCloudCompute | 286 | 11.5% | 8.2% | 26.7% | 7.1% | 7.1% | 59.1% (287/486) | 131 | 6.0 秒 | 0 円 (従量課金でない) |
| claudeHaiku | 390 | 6.0% | 2.4% | 18.0% | 1.2% | 4.2% | 94.7% (460/486) | 0 | 4.5 秒 | $0.00056 (トークンの数のある 486/486 問の平均。合計 $0.27) |
| claudeOpus | 390 | 4.9% | 0.0% | 22.0% | 0.0% | 0.0% | 96.7% (470/486) | 0 | 2.8 秒 | $0.01268 (トークンの数のある 486/486 問の平均。合計 $6.16) |
| openAI | 362 | 7.9% | 2.4% | 29.6% | 1.2% | 1.1% | 89.3% (434/486) | 0 | 3.8 秒 | $0.00034 (トークンの数のある 486/486 問の平均。合計 $0.16) |
| gemini | 354 | 8.2% | 7.1% | 21.4% | 3.5% | 6.1% | 86.8% (422/486) | 0 | 0.8 秒 | $0.00051 (トークンの数のある 486/486 問の平均。合計 $0.25) |

1 問あたりの費用は、入力のトークンの数を通常の入力の単価で、出力のトークンの数を出力の単価で換算した値。Claude の入力の数はキャッシュの作成と読み込みを含む合計で、キャッシュの作成と読み込みの料金の区分は考えていない

種類ごとの列は「悪い問い / 読んだ問い」。読んだ数と悪い数:

- onDevice: comprehension 52/62, fillInTheBlank 3/19, written 46/72, summaryTrueFalse 35/78 / 主な類型 {"wrongModelAnswer": 50, "unclearQuestion": 30, "answerFormMismatch": 26, "multipleCorrectAnswers": 11, "answerNotInText": 10, "answerableWithoutReading": 5, "copiedText": 4}
- privateCloudCompute: comprehension 7/85, fillInTheBlank 16/60, written 6/85, summaryTrueFalse 4/56 / 主な類型 {"multipleCorrectAnswers": 7, "answerFormMismatch": 6, "unclearQuestion": 6, "wrongModelAnswer": 4, "trivialDetail": 3, "answerNotInText": 3, "answerableWithoutReading": 2, "other": 2}
- claudeHaiku: comprehension 2/85, fillInTheBlank 18/100, written 1/85, summaryTrueFalse 5/120 / 主な類型 {"multipleCorrectAnswers": 16, "wrongModelAnswer": 6, "answerableWithoutReading": 2, "unclearQuestion": 1, "trivialDetail": 1}
- claudeOpus: comprehension 0/85, fillInTheBlank 22/100, written 0/85, summaryTrueFalse 0/120 / 主な類型 {"multipleCorrectAnswers": 21, "trivialDetail": 1}
- openAI: comprehension 2/85, fillInTheBlank 29/98, written 1/85, summaryTrueFalse 1/94 / 主な類型 {"multipleCorrectAnswers": 24, "trivialDetail": 4, "unclearQuestion": 2, "answerableWithoutReading": 2, "wrongModelAnswer": 1}
- gemini: comprehension 6/85, fillInTheBlank 15/70, written 3/85, summaryTrueFalse 7/114 / 主な類型 {"multipleCorrectAnswers": 10, "wrongModelAnswer": 9, "unclearQuestion": 5, "trivialDetail": 2, "answerNotInText": 2, "answerFormMismatch": 2, "copiedText": 1}
