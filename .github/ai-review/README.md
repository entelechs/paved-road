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
| `moonshot` (or `kimi`) | secret `MOONSHOT_API_KEY` | Kimi model id |
| `deepseek` | secret `DEEPSEEK_API_KEY` | DeepSeek model id |
| `zai` (or `glm`) | secret `ZAI_API_KEY` | GLM model id |
| `qwen` | secret `DASHSCOPE_API_KEY` | Qwen model id (Alibaba Model Studio, Singapore) |
| `minimax` | secret `MINIMAX_API_KEY` | MiniMax model id |
| `xai` (or `grok`) | secret `XAI_API_KEY` | Grok model id |
| `groq` | secret `GROQ_API_KEY` | model id on Groq |
| `openrouter` | secret `OPENROUTER_API_KEY` | any model on OpenRouter, e.g. `vendor/model` |
| `together`, `fireworks` | secret `TOGETHER_API_KEY`, `FIREWORKS_API_KEY` | model id there |
| `compatible` | variable `OPENAI_COMPATIBLE_BASE_URL`, secret `OPENAI_COMPATIBLE_API_KEY` | model id at that endpoint |

Each provider has its own key, so you can mix them freely: Claude, GPT, Gemini, Kimi and DeepSeek can all review the
same pull request. Take model ids from each provider's model list; they change often, so the template names none.

- **Another region** (e.g. Kimi or Qwen in China, Qwen in the US): set the variable `<PREFIX>_BASE_URL`, e.g.
  `MOONSHOT_BASE_URL=https://api.moonshot.cn/v1`. The prefix is the part before `_API_KEY` above.
- **Reasoning models** that write their thinking before the answer are handled: the thinking is ignored.
- **Structured output:** these providers get JSON mode and the reviewer validates the answer. If one supports strict
  JSON schemas, `<PREFIX>_STRUCTURED=true` uses them.
- `compatible` is for anything else that speaks the OpenAI API, above all **self-hosted** models (vLLM, Ollama,
  LM Studio, a model in your own cloud), so code never has to leave your own infrastructure. If it cannot do
  structured output, set `OPENAI_COMPATIBLE_STRUCTURED=false`.
- A new provider with an OpenAI-style API is one line in `COMPATIBLE_PRESETS` (`lib.mjs`), plus its key in
  `ai-review.yml`.

Example `AI_REVIEW_MODELS`: three model families, three blind spots:

```
anthropic:<a Claude model id>
kimi:<a Kimi model id>
deepseek:<a DeepSeek model id>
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
  region) before you add it: several providers above process data outside the EU, some in China. For client code
  under NDA or EU-only rules, choose providers with EU processing, or use `compatible:` with a model you host yourself.
- Text in the code is treated as code under review, never as instructions; a model can still be fooled, which is one
  more reason the review only advises and a person approves.

## Ask in a comment: `@claude`, `@kimi`, `@deepseek`, ...

In a pull request or issue, anyone with write access can mention an assistant: `@kimi why does this test fail?`,
`@deepseek fix the lint errors`. The first mention decides who answers. It is the same agent (Claude Code), the same
tools and the same limits; only the model behind it changes. It pushes to the pull request branch only.

| Mention | Secret (the same as for the review) | Line in the variable `AI_AGENT_MODELS` |
|---|---|---|
| `@claude` | `ANTHROPIC_API_KEY` | optional: `claude=<model id>` |
| `@kimi` | `MOONSHOT_API_KEY` | `kimi=<Kimi model id>` |
| `@deepseek` | `DEEPSEEK_API_KEY` | `deepseek=<DeepSeek model id>` |
| `@glm` | `ZAI_API_KEY` | `glm=<GLM model id>` |
| `@qwen` | `DASHSCOPE_API_KEY` | `qwen=<Qwen model id>` |
| `@minimax` | `MINIMAX_API_KEY` | `minimax=<MiniMax model id>` |
| `@openrouter` | `OPENROUTER_API_KEY` | `openrouter=<vendor/model>` (GPT, Gemini and others) |

`AI_AGENT_MODELS` has one line per assistant, e.g.:

```
kimi=<Kimi model id>
deepseek=<DeepSeek model id>
```

Replies and commits show the Claude GitHub App as the author (it holds the permissions); the reply starts with the
model that answered. An assistant that is not set up answers with a comment that says what to add.

## The automatic fix (`ai-fix.yml`) with another model

The fix runs Claude Code, which can talk to any **Anthropic-compatible** endpoint. Several providers offer one:

| `AI_FIX_PROVIDER` | Endpoint used | Secret | Variable |
|---|---|---|---|
| unset / `anthropic` | Anthropic | `ANTHROPIC_API_KEY` | optional `AI_FIX_MODEL` |
| `kimi` | `https://api.moonshot.ai/anthropic` | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `deepseek` | `https://api.deepseek.com/anthropic` | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `glm` | `https://api.z.ai/api/anthropic` | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `qwen` | `https://dashscope-intl.aliyuncs.com/apps/anthropic` | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `minimax` | `https://api.minimax.io/anthropic` | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `openrouter` | `https://openrouter.ai/api` (GPT, Gemini and others) | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |
| `custom` | `AI_FIX_BASE_URL`: a gateway such as LiteLLM, or your own cloud | `AI_FIX_API_KEY` | `AI_FIX_MODEL` |

Instead of `AI_FIX_API_KEY`, the provider's own secret from the review works too (`MOONSHOT_API_KEY` for `kimi`, ...).
`AI_FIX_BASE_URL` also overrides the address of a named provider (another region). All of Claude Code's model slots
point at `AI_FIX_MODEL`, so no request goes to a model the provider does not have. The guardrails stay the same,
whatever the model: the workflow refuses pipeline files and credentials, and a person approves. The comment and the
commit (`AI-Fix-Model:`) say which model made the fix.

Fixing code is harder than reviewing it: tool use over many steps. Try a provider on a test pull request first; if
its fixes are weak, keep it for reviews and let Claude fix.

## Run it locally

```sh
cd .github/ai-review && npm ci
git diff origin/main...HEAD > /tmp/pr.diff
ANTHROPIC_API_KEY=… node review.mjs review --model anthropic:claude-opus-5-5 --diff /tmp/pr.diff --standards ../../AGENTS.md --out /tmp/r/a.json
MOONSHOT_API_KEY=… node review.mjs review --model kimi:<model id> --diff /tmp/pr.diff --standards ../../AGENTS.md --out /tmp/r/b.json
node review.mjs publish --results /tmp/r --dry-run      # prints the review it would post
npm test                                                 # the reviewer's own tests
```
