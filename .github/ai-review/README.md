# AI review: any model, any provider

Every pull request is reviewed by the models listed in the repository variable `AI_REVIEW_MODELS`, one per line
(or comma-separated) as `provider:model`. Each model reviews the diff **independently** against `AGENTS.md`;
then one job merges the results into a single GitHub review:

- inline comments on the changed lines, with severity (🔴 blocker, 🟠 major, 🟡 minor) and a suggested fix;
- under each comment, **how many models raised it**: independent agreement is the strongest signal you get;
- one summary comment, updated on every push. It opens with **what this pull request changes**, in plain language
  for the person who approves the release: what changes for users, which parts, what could go wrong in production,
  and how to test it on the preview. Then a table per model (verdict, number of findings, summary).

Different model families have different blind spots, so two or three models from different providers catch more
than one. One model is fine to start.

## Providers

| `provider:` | Secret(s) / variable(s) | `model` is |
|---|---|---|
| `anthropic` | secret `ANTHROPIC_API_KEY` | model id, e.g. `claude-opus-5-5`, `claude-sonnet-5-5` |
| `openai` | secret `OPENAI_API_KEY` | model id from the OpenAI model list |
| `google` | secret `GOOGLE_GENERATIVE_AI_API_KEY` | Gemini model id |
| `mistral` | secret `MISTRAL_API_KEY` | Mistral model id |
| `azure` | secret `AZURE_API_KEY`, variable `AZURE_RESOURCE_NAME` | your deployment name |
| `compatible` | variable `OPENAI_COMPATIBLE_BASE_URL`, secret `OPENAI_COMPATIBLE_API_KEY` | model id at that endpoint |

`compatible` covers anything that speaks the OpenAI API: OpenRouter (one key, many models), Groq, Together,
DeepSeek, and self-hosted models with vLLM, Ollama or LM Studio, so code never has to leave your own infrastructure.
If such a model cannot do structured output, set the variable `OPENAI_COMPATIBLE_STRUCTURED=false`; the reviewer
then asks for plain JSON and validates it.

Example:

```
anthropic:claude-opus-5-5
openai:<an OpenAI model id>
compatible:<a model on your OpenRouter or vLLM endpoint>
```

## Settings (repository variables)

| Variable | Default | What |
|---|---|---|
| `AI_REVIEW_MODELS` | empty = off | The models, as above |
| `AI_REVIEW_STANDARDS` | `AGENTS.md` | The file with your standards, sent with every review |
| `AI_REVIEW_FAIL_ON` | `none` | `blocker` = the check fails on a blocker (otherwise advisory) |
| `AI_REVIEW_MIN_AGREE` | `1` | With `blocker`: how many models must each call it a blocker |
| `AI_REVIEW_MAX_INLINE` | `15` | Inline comments per review; the rest go in the summary |
| `AI_REVIEW_MAX_CHARS` | `120000` | Diff size sent to each model; larger files are listed as not reviewed |

A good policy once you trust it: three models from different providers, `AI_REVIEW_FAIL_ON=blocker`,
`AI_REVIEW_MIN_AGREE=2`. A merge is then blocked only when two independent models both call something a blocker.

## Security

- The review jobs hold the model keys but have read-only access to the repository; only the publish job can comment,
  and it runs no model.
- The reviewer's code comes from the **base** branch, so a pull request cannot change the reviewer that reviews it.
- Pull requests from forks and Dependabot are not reviewed: they never see your keys.
- What is sent to the providers: the diff and `AGENTS.md`. Check each provider's data terms (no training on API data,
  region). For code that must stay in-house, use `compatible:` with a model you host yourself.
- Text in the code is treated as code under review, never as instructions; a model can still be fooled, which is one
  more reason the review only advises and a person approves.

## Run it locally

```sh
cd .github/ai-review && npm ci
git diff origin/main...HEAD > /tmp/pr.diff
ANTHROPIC_API_KEY=… node review.mjs review --model anthropic:claude-opus-5-5 --diff /tmp/pr.diff --standards ../../AGENTS.md --out /tmp/r/a.json
node review.mjs publish --results /tmp/r --dry-run      # prints the review it would post
npm test                                                 # the reviewer's own tests
```
