---
title: Model routing
layout: default
parent: "Review & governance"
nav_order: 2
permalink: /model-routing.html
description: "How model routing cuts AI token spend: the routing patterns, what Copilot Fusion, Copilot Auto and the Claude advisor do, what the research says works, and how the RobOS Model router uses the open-source LiteLLM router to route every call and measure the savings."
---

# Model routing
{: .no_toc }

Model routing means sending each piece of AI work to the cheapest model that can do it well, and paying for a bigger model only when the work needs one. This page explains the patterns, what the AI vendors ship today, what the research says actually saves tokens, why RobOS thinks the router should be open source and owned by you, and how to measure the savings on your own work.
{: .fs-6 }

{: .note }
RobOS ships a **Model router** built on [**LiteLLM**](https://github.com/BerriAI/litellm){: target="_blank" rel="noopener" }, an open-source (MIT) AI gateway. LiteLLM's complexity router scores every model call inside a Claude Code run, on your machine and without calling a model, and sends it to a small model such as Claude Haiku or a large one such as Claude Sonnet. RobOS adds what LiteLLM does not do: it retries a failed task on the large model, checks the result with your tests, and records which model handled each call and what it cost. See [Use the RobOS Model router](#use-the-robos-model-router).

<details open markdown="block">
  <summary>On this page</summary>
  {: .text-delta }
1. TOC
{:toc}
</details>

## The short version

- **Most agent steps are routine.** Reading files, running tests, renaming, writing a commit message. A small model does these about as well as a frontier model, at a fraction of the price.
- **Routing is now mainstream.** GitHub Copilot ships Auto and Copilot Fusion, Anthropic ships an advisor tool, and open-source routers such as vLLM Semantic Router and RouteLLM exist. This is a well-studied space, not a new idea.
- **The model roster matters more than the router.** A 2026 study of six commercial routers found none beat a random choice between two well-chosen models at the same cost. Pick a good cheap model and a good strong model first, then make the router clever.
- **Parallel agents are not automatically cheaper.** Anthropic measured multi-agent systems at about 15 times the tokens of a chat. Many small workers save money only when each gets a narrow job and a cheap check.
- **Whoever sells the tokens should not be the only one grading how many you needed.** Vendor routers are real and do save money, but their model pool, judge and measurements sit inside the company that bills you per token. The RobOS Model router runs the open-source LiteLLM router on your own machine, keeps its policy in a file you can read, and records every call so you can check the savings yourself.

## Why routing saves tokens

Two facts make routing worth doing.

**The price spread is large.** Within one vendor, the smallest current model usually costs a small fraction of the largest per token, and a local model through Ollama costs no API tokens at all. NVIDIA researchers put serving a 7B model at about 10 to 30 times cheaper than serving a 70B to 175B model ([Belcak et al., 2025](https://arxiv.org/abs/2506.02153){: target="_blank" rel="noopener" }).

**Most of the work is easy.** The same NVIDIA paper argues that agent subtasks are mostly "repetitive, narrow and non-conversational," and estimates (by judgment, not measurement) that small models could handle about 40% to 70% of the model calls in three open-source agents. The routing research agrees:

| Study | What it did | Reported result |
|:---|:---|:---|
| [FrugalGPT](https://arxiv.org/abs/2305.05176){: target="_blank" rel="noopener" } (Stanford, 2023) | A cascade: try cheap models first, stop when a scorer trusts the answer | Matched GPT-4 with up to 98% lower cost on its benchmarks |
| [RouteLLM](https://sky.cs.berkeley.edu/project/routellm/){: target="_blank" rel="noopener" } (LMSYS / Berkeley, 2024) | Routers trained on Chatbot Arena preferences pick a strong or weak model per prompt | Over 85% cost reduction on MT Bench, 45% on MMLU and 35% on GSM8K while keeping 95% of GPT-4's quality |
| [Copilot Fusion benchmark](https://artificialanalysis.ai/articles/github-copilot-fusion-orchestrates-anthropic-and-openai-models-to-balance-performance-and-cost){: target="_blank" rel="noopener" } (Artificial Analysis, October 2026) | Fusion Max against Claude Code with Opus 5.5 at Max effort on coding-agent tasks | $5.59 against $11.42 per task (about 51% less), scoring 60 against about 62 on their Coding Agent Index |
| [Advisor strategy](https://claude.com/resources/articles/the-advisor-strategy){: target="_blank" rel="noopener" } (Anthropic, April 2026) | A cheap executor consults Opus only at decision points | Sonnet plus an Opus advisor scored 2.7 points higher than Sonnet alone on SWE-bench Multilingual at 11.9% lower cost per task |

Note the pattern: the savings come from not running the expensive model on every step, and the quality comes from a cheap way to notice when a step is hard.

## The routing patterns

Every product on this page is a mix of these six patterns.

| Pattern | How it works | Where the tokens go | Main risk |
|:---|:---|:---|:---|
| **Fixed tiers** | You map kinds of work to models ahead of time: commit messages to a small model, design to a large one | Predictable; no routing overhead | The map is wrong for unusual tasks |
| **Classifier router** | A small model or classifier reads the prompt and picks the model | One cheap call per request, then one model | The classifier misjudges difficulty (see the evidence below) |
| **Cascade** | A cheap model answers first; a judge accepts it or escalates to a stronger model | Cheap draft, plus the strong model only on escalation | Paying twice when the cheap draft is usually rejected |
| **Advisor** | A cheap model does the whole task and asks a strong model for guidance only at decision points | Mostly cheap tokens; short, expensive advice | The cheap model does not know it is stuck |
| **Critique** | One model drafts, others review, the drafter revises | Several models per step | Review costs more than it catches on easy work |
| **Fan-out** | A coordinator splits the job; many workers run in parallel on narrow pieces | Many calls, each with a small context | Context gets copied to every worker, so tokens multiply |

The first four mainly cut cost. Critique and fan-out mainly buy quality or speed, and they cut cost only when the workers are much cheaper than the coordinator and each worker's context stays small.

## What the vendors ship (December 2026)

### GitHub Copilot Auto

[Auto model selection](https://docs.github.com/en/copilot/concepts/models/auto-model-selection){: target="_blank" rel="noopener" } picks a model per task using two signals, live system health and task complexity, and it routes "along natural cache boundaries" so switching models does not throw away cached tokens. You can set it to Efficiency, Balance or Intelligence. Paid plans get a 10% discount on model costs when using Auto in Copilot Chat or the cloud agent. It is a classifier router.

### GitHub Copilot Fusion

[Copilot Fusion](https://docs.github.com/en/copilot/concepts/models/copilot-fusion){: target="_blank" rel="noopener" } was announced at GitHub Universe on October 28, 2026 and is generally available in VS Code, the Copilot CLI, the Copilot app and JetBrains IDEs. GitHub describes it as "not a model" but an orchestration engine. It is the closest product to what this page describes:

- **Three execution patterns per prompt:** Single (one model), Cascade (an efficient model drafts and a judge accepts or escalates) and Critique (one model drafts, several critique in parallel, the drafter revises).
- **Effort levels:** Standard picks one model per task; High and Max may orchestrate several models and so can use more credits than Standard.
- **Mixed vendors:** Artificial Analysis identified Claude Opus 5.5, Claude Sonnet 5.5 and OpenAI GPT-6 models in the pool. The pool changes over time, and hovering over a response shows which models were used.
- **Local models, in preview:** at Fusion Standard only, Fusion may use a locally installed model (MAI Code on Windows, or Qwen through Ollama in Copilot CLI).
- **Billing:** each model used is billed at its standard rate, with a 30% discount for paid plans through November 30, 2026.
- **Caveats from GitHub's own docs:** a discarded draft's file edits are not undone automatically; Fusion does not start subagents; its context window is the smallest among the models it uses.

GitHub's November 17 update reported Fusion Max at 71.2% on Terminal-Bench 4.1 and said it costs 57% less than Opus 5.5. The broader "up to 77%" saving quoted at launch came from a GitHub-run evaluation whose per-task results were not published ([VentureBeat](https://venturebeat.com/orchestration/github-copilot-fusion-mixes-models-to-achieve-near-opus-5-5-coding-performance-at-half-the-per-task-cost){: target="_blank" rel="noopener" }).

**Is Fusion doing what RobOS wants to do?** In mechanism, largely yes: cascades, critique and a mixed-vendor pool are the right ideas, and the independent benchmark shows real savings. The difference is ownership. The policy, the judge, the pool and the benchmark that says it worked are all chosen by the company that bills for the tokens, and you can route only among the models that company resells.

### Claude Code and the Claude API

- **Advisor tool.** Claude Code's [`/advisor`](https://code.claude.com/docs/en/advisor){: target="_blank" rel="noopener" } pairs a cheaper main model with a stronger advisor that Claude consults before committing to an approach, when an error keeps recurring, or before declaring a task done. The API version is the [advisor tool](https://platform.claude.com/docs/en/agents-and-tools/tool-use/advisor-tool){: target="_blank" rel="noopener" }. Advice is typically 400 to 700 tokens, billed at the advisor's rate. In Anthropic's BrowseComp numbers, Haiku with an Opus advisor scored 41.2% against 19.7% for Haiku alone; that still trailed Sonnet alone, but at 85% lower cost per task.
- **`opusplan`** uses Opus in plan mode and Sonnet to carry out the plan: fixed tiers by phase.
- **Subagents** can each set their own `model`, so a coordinator can hand narrow jobs to a cheaper model: fan-out.

### Open-source routers

- [**vLLM Semantic Router**](https://github.com/vllm-project/semantic-router){: target="_blank" rel="noopener" } routes each request by asking one decision model typed questions and applying rules to the answers. Version 0.5 (December 2026) can sit in front of Claude Code, Codex or Pi, tells main, subagent and compaction calls apart, tracks cost against a baseline, keeps routing records by default and can shadow-dispatch to other candidates to compare.
- [**RouteLLM**](https://github.com/lm-sys/RouteLLM){: target="_blank" rel="noopener" } is the reference framework for strong/weak routing, with routers trained on public preference data.
- [**LiteLLM**](https://github.com/BerriAI/litellm){: target="_blank" rel="noopener" } (MIT) is a gateway that puts many providers behind one OpenAI- and Anthropic-compatible API. Its [complexity router](https://docs.litellm.ai/docs/tutorials/claude_code_autorouter){: target="_blank" rel="noopener" } scores each request on its own machine in under a millisecond (length, code, reasoning words, technical terms, multi-step patterns), maps the score to a SIMPLE, MEDIUM, COMPLEX or REASONING tier, and sends it to that tier's model. It works as a drop-in endpoint for Claude Code. **This is the router RobOS uses.**

RobOS chose LiteLLM over vLLM Semantic Router because LiteLLM installs with `pip`, runs on any laptop's CPU, and its default classifier costs no model call. vLLM Semantic Router is the more powerful option for a team server: it runs in containers, its decision model needs about 12 GiB of memory, and it is set up through its own dashboard.

## What the evidence says, and what it doesn't

**Clever routers often lose to a good pair of models.** [*Dynamic LLM Routers are Often Misguided*](https://arxiv.org/abs/2610.02762){: target="_blank" rel="noopener" } (Fastino Labs, 2026) tested six commercial routers in 14 settings. None beat a router that picks randomly between two well-chosen models at the same cost, and some trailed it by more than 10 points. The routers were close to blind to difficulty: no router's correlation between how hard a query was and how strong a model it chose exceeded 0.20, and several sent short-answer questions to stronger models even though short answers were the easier ones. Their best pair, Gemini 3.7 Flash and Opus 5, was only 1.6 points apart at a 96% discount, which leaves a router little to win. The lesson for a presentation: **choose the roster first, compare every router to a random baseline, and be suspicious of savings measured only by the vendor.**

**Escalation works when there is a cheap signal.** Cascades and advisors win when something cheap can tell a good answer from a bad one: tests pass, the code compiles, the output validates against a schema. In coding, that signal is often free. In open-ended chat it is not, and the judge becomes its own cost.

**Parallelism buys quality, and you pay for it in tokens.** Anthropic's [multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system){: target="_blank" rel="noopener" } (June 2025) scored 90.2% higher than a single agent on its research evaluation, and agents used about 4 times the tokens of chat while multi-agent systems used about 15 times. Token use alone explained 80% of the performance difference on BrowseComp. Fan-out is a way to spend more tokens for a better answer unless the workers are much cheaper and their contexts much smaller.

**Switching models can cost more than it saves.** Prompt caches belong to one model. Moving a long conversation to another model re-reads the whole context at full price, which is why Copilot routes only "along natural cache boundaries" and Claude Code's advisor leaves the main model's cache intact. A router that switches models mid-conversation can erase its own savings.

## Who should own the router

The argument RobOS makes is about incentives, not bad faith.

Since June 1, 2026, GitHub Copilot bills agent use in AI Credits at each model's API rate, counting input, output and cached tokens ([GitHub](https://github.blog/news-insights/company-news/github-copilot-is-moving-to-usage-based-billing/){: target="_blank" rel="noopener" }). That is a fair way to price, and GitHub explained it plainly: agentic use costs a lot more to serve. But it also means the company that runs the IDE, picks the router's model pool, writes the judge, and publishes the benchmark is paid more when more tokens are used.

To be fair to the vendors: they also have reasons to route. Cheaper models cost them less to serve, they discount routed use (30% for Fusion, 10% for Auto), and the independent Fusion benchmark shows real savings. Nobody needs to waste tokens on purpose for the incentive to matter. It shows up in quieter choices:

- **The pool.** A vendor router can only pick models the vendor sells. It will not send a step to a free local model unless the vendor ships one (Fusion's local-model support is a preview limited to the Standard level).
- **The judge and the escalation threshold.** How quickly a cascade gives up on the cheap model is a dial, and it is set out of your sight.
- **The measurement.** Savings are reported against the vendor's own most expensive option, on benchmarks the vendor chose.
- **Reuse.** The largest saving is not generating the same thing twice. A seller paid per token has little reason to build that.

An open router changes who holds each dial:

| | Vendor router | Open router run by you |
|:---|:---|:---|
| Routing policy | Inside the service, changes without notice | A file in your repository you can read and review |
| Model pool | Models the vendor resells | Any model LiteLLM can reach, from any vendor, including local models through Ollama |
| Judge | The vendor's model | Your tests, linters and schema checks first, a model only when needed |
| Logs | The vendor's usage page | Every call, model and token count on your machine |
| Proof of savings | The vendor's benchmark | Your tasks, against a random two-model baseline |

RobOS is open source and run as a community project, so it has no tokens to sell. That is the point of putting the router there, and the [RobOS Model router](#use-the-robos-model-router) holds each of those dials on your side of the table.

## The extreme case: many small models, a medium model when needed

The bold version of the idea is to stop running one large model through a whole task. Instead:

1. **Break the job down.** A coordinator splits the work into narrow pieces. In RobOS that does not have to be an AI at all: a KGraph already describes the components, their tasks and how each one is verified, so the plan can come from the graph. When it does need a model, a medium model is enough.
2. **Give each piece to a small model with a small context.** A worker gets one file, one interface and one test, not the whole repository. Small context is what keeps fan-out from multiplying tokens.
3. **Check with machines first.** Tests, compilers, linters and SHACL shape validation are the judge. They cost no tokens and they do not tire.
4. **Escalate only what fails.** A piece that fails its checks twice goes to a medium model. The frontier model appears only as an advisor at real decision points, such as choosing an architecture or breaking a repeated failure.
5. **Keep what passed.** A verified piece is stored so the next job reuses it instead of generating it again. That is the [Skill Commons]({{ '/commons/' | relative_url }}) idea, and it is where most of the long-run savings would come from.

When this works: the job splits into independent pieces that each have a cheap check, which describes a lot of application code. When it does not: tightly coupled changes across many files, unclear requirements, and work with no test to judge it. There the coordinator spends more tokens explaining the context to workers than one strong model would spend doing the work.

This combines Anthropic's advisor strategy (cheap models do the work, a strong model advises at decision points) with NVIDIA's argument that small models should be the default and large models the exception. What RobOS adds is the written-down context, the KGraph, that lets a small model work on a narrow piece without reading everything.

## Use the RobOS Model router

The Model router is an entry in the AI agent list, next to Codex, AGY, Claude Code and GitHub Copilot. Under it are two layers:

| Layer | Software | What it decides |
|:---|:---|:---|
| Per call | **LiteLLM** complexity router, running as a local proxy | Which model answers each request Claude Code makes while it works: reading a file and a small edit go to the small model, a multi-step design question to the large one. |
| Per task | **RobOS Model router** ([`model-router.js`](https://github.com/nddipiazza/robos/blob/main/packages/robos-agent-client/model-router.js)) | Whether the task starts on LiteLLM's mix or goes straight to the large model, whether it passed (agent result plus your `verify` command), and whether to retry it once on the large model. It also keeps the ledger. |

LiteLLM is what makes routing inside a task possible. A coding agent makes dozens of model calls per task, and most of them are routine. Picking one model per task, as the rules engine below does, still runs every one of those calls on the model chosen at the start.

![RobOS Agents showing the Model router page: LiteLLM complexity router in use with Claude Haiku as the small model and Claude Sonnet as the large one, a cost per passing task table, and a calls per model table where Haiku handled 79% of calls]({{ '/assets/images/screenshots/model-router-agents-manager.png' | relative_url }})
{: .robos-zoomable-img }

*The Model router page in RobOS Agents, with a sample ledger. Look at the **Routing engine** section, which names LiteLLM and its two models, and the **Calls per model** table at the bottom: Haiku answered 34 of 43 calls (79%) for $0.01, and Sonnet the other 9 for $0.15.*

### What happens when you run a task

1. **RobOS starts LiteLLM** on `127.0.0.1:4141` the first time it is needed. It writes the LiteLLM config from your policy to `~/.config/robos/model-router/litellm-config.yaml`, passes your API keys from `pass` as environment variables, and protects the proxy with a random key that only RobOS knows. Later tasks reuse the running proxy.
2. **RobOS starts Claude Code pointed at the proxy.** It sets `ANTHROPIC_BASE_URL` to the proxy and the model to `robos-auto`. Claude Code's own small and large model aliases are mapped to `robos-small` and `robos-large`, so its background calls and subagents go through the router too. The proxy needs no Claude Code sign-in.
3. **LiteLLM routes every call.** For each request it scores the prompt and picks a tier. By default SIMPLE and MEDIUM requests go to the small model and COMPLEX and REASONING requests to the large one.
4. **RobOS checks the result.** An attempt fails when Claude Code reports an error, exits with an error code, returns no answer, or when your `verify` command (for example `npm test`) fails.
5. **RobOS escalates once.** A failed attempt is retried with every call pinned to the large model (`robos-large`), with a note telling it what failed and that the working tree may hold partial changes.
6. **Both layers write to the ledger.** A small LiteLLM callback (`robos_ledger.py`) logs every call with the model LiteLLM chose, its tokens and LiteLLM's price for it, tagged with the task. RobOS adds up each attempt's calls in `~/.config/robos/model-router-ledger.jsonl`.

Quick requests (generate buttons, the **?** quick-ask) take the same path without Claude Code: RobOS sends the prompt to the proxy's `robos-auto` model and LiteLLM picks the model.

### Set it up

1. **Save an API key.** LiteLLM calls the model APIs directly, so it needs an API key, not a Claude Code or Copilot subscription sign-in. Save an Anthropic key in **RobOS Preferences > AI**; it is stored in `pass` at `robos/ai/anthropic-key`, the same place API mode uses.
2. **Install LiteLLM.** Open **RobOS Agents**, select **Model router**, and click **Install LiteLLM**. It creates a Python virtual environment in `~/.local/share/robos/litellm` and runs `pip install litellm[proxy]`. From a terminal: `node packages/robos-agent-client/model-router.js install-litellm`.
3. **Pick it.** Choose **Model router** as the AI agent in Task Implementer, or click **Set as Active** in RobOS Agents for quick requests. Claude Code must be installed.

The **Routing engine** section of the Model router page says which engine is in use and why. Without LiteLLM or an API key, the router falls back to its built-in rules engine, described [below](#without-litellm-the-rules-engine).

### Where you can pick it

| Where | How |
|:---|:---|
| [Task Implementer]({{ '/task-implementer/' | relative_url }}), and other apps with the AI agent and Model fields (Audio Player, Movie Player, Party Game, Personality) | Choose **Model router** under **AI agent**. The **Model** field becomes the assignment: **Routing policy** (the default), **Always small**, **Always large**, or **Random small or large**. |
| Quick requests: generate buttons, the **?** quick-ask, the Knowledge Graph AI Co-Pilot, RobOS Voice | Open **RobOS Agents**, select **Model router**, and click **Set as Active**. |
| Command line | `node packages/robos-agent-client/model-router.js policy` prints the policy and engine in effect, `init` writes a starter policy file, `report` prints the ledger summary and calls per model, and `stop-litellm` stops the proxy. |

Dev Central and PR Review CI recovery still start their own fixed agents and do not offer it.

### The policy file

The defaults need no file. To change them, click **Create policy file** in RobOS Agents, or run `model-router.js init`, and edit `~/.config/robos/model-router.json`:

```json
{
  "engine": "auto",
  "litellm": {
    "models": {
      "small": "anthropic/claude-haiku-5-5",
      "large": "anthropic/claude-sonnet-5-5"
    },
    "tiers": { "SIMPLE": "small", "MEDIUM": "small", "COMPLEX": "large", "REASONING": "large" },
    "classifier": "heuristic",
    "port": 4141
  },
  "routes": { "one-shot": "small", "plan": "large", "implement": "small" },
  "escalate": { "to": "large", "maxAttempts": 2 },
  "verify": "npm test",
  "assignment": "policy"
}
```

- **engine:** `auto` uses LiteLLM when it is installed and has keys, and the rules engine otherwise. `litellm` refuses to run without it; `rules` never uses it.
- **litellm.models:** any [LiteLLM model name](https://docs.litellm.ai/docs/providers){: target="_blank" rel="noopener" }, so the small model can come from another vendor or run locally, for example `"small": "ollama/qwen3-coder"` with `"large": "anthropic/claude-sonnet-5-5"`. A model entry can also be an object of LiteLLM parameters, such as `{ "model": "openai/gpt-5-mini", "api_base": "..." }`. Keys for `anthropic/`, `openai/` and `gemini/` models come from `pass`; Ollama needs none. Claude Code works best when the large model is a Claude model, because it is built around Claude's tool use.
- **litellm.tiers:** which of the two models each LiteLLM tier uses. Send MEDIUM to `large` if the small model struggles with your code.
- **litellm.classifier:** how LiteLLM decides the tier for each call. The default, `heuristic`, costs nothing. See [LiteLLM classifiers](#litellm-classifiers) for the others and how to switch.
- **litellm.complexityRouter:** optional settings passed straight to LiteLLM's `complexity_router_config`, such as its tier boundaries or a classifier's own settings. They win over anything RobOS fills in. See the [LiteLLM complexity router docs](https://docs.litellm.ai/docs/auto_router/){: target="_blank" rel="noopener" }.
- **routes:** `large` pins that kind of work to the large model; anything else lets LiteLLM decide. Plans start on the large model by default.
- **verify:** a shell command run in the task's working directory after each implementation attempt. It runs with your permissions, like the agent itself.
- **assignment:** the default for runs that do not set one; `random` makes every run a baseline run.

A repository can override any of these with `.robos/model-router.json` in its root, for example to set its own `verify` command. Read a repository's file before you run the router in it, because its `verify` command runs on your machine.

### LiteLLM classifiers

The classifier is the part of LiteLLM's complexity router that looks at a request and names its tier: SIMPLE, MEDIUM, COMPLEX or REASONING. The tier then picks the model through `litellm.tiers`. LiteLLM ships several classifiers. They trade the same thing: a classifier that reads the request with a model judges better, but every routing decision then costs a model call.

| `litellm.classifier` | How it decides | Model call to decide? | What RobOS fills in |
|:---|:---|:---|:---|
| `heuristic` (default) | Scores the request on seven weighted signals: length, code, reasoning words such as "step by step", technical terms, simple-question phrases, multi-step patterns and question count. The score maps to a tier. | No, under 1 ms | Nothing |
| `heuristic_v2` | A calibrated model bundled with LiteLLM, trained on the UltraFeedback dataset, predicts how likely each tier is to succeed on similar requests and picks the cheapest tier that clears a threshold (0.75 by default). | No | Nothing. Set `heuristic_v2_success_threshold` in `complexityRouter` to change the threshold. |
| `llm` | Asks a model to read the request and name the tier. | Every request | The small model as the judge |
| `heuristic_first` | Scores locally first. Requests the scorer puts at or below a ceiling tier route at once; only harder-looking ones go to the model judge, which can still send them to the small model. | Only above the ceiling | Ceiling `MEDIUM`, so the judge is asked only when the scorer would pay for the large model. The small model is the judge. |
| `hybrid` | Scores locally and trusts the score unless it lands close to a tier boundary. Only those close calls go to the model judge. | Only near a boundary | Margin `0.03`; the small model is the judge |
| `capability` | NVIDIA NeMo Switchyard's capability forecast: a model estimates the chance that the efficient model completes the whole task, and a fixed threshold decides. Any unusable answer goes to the capable model. | Every request | Efficient tier SIMPLE, capable tier REASONING, threshold 0.5 rising by 0.1 for uncertain tasks; the small model is the judge |

**Switch with one line.** Set `litellm.classifier` in `~/.config/robos/model-router.json` (or a repository's `.robos/model-router.json`):

```json
{ "litellm": { "classifier": "heuristic_first" } }
```

RobOS rewrites the LiteLLM config and restarts the proxy on the next routed request, because the config changed. The **Routing engine** section in RobOS Agents shows the classifier in use. To use the large model as the judge, add `"classifierModel": "large"`.

**Tune or go further with `complexityRouter`.** Anything there goes into LiteLLM's `complexity_router_config` unchanged and wins over RobOS's defaults:

```json
{
  "litellm": {
    "classifier": "hybrid",
    "complexityRouter": { "hybrid_boundary_margin": 0.08 }
  }
}
```

The same field reaches the classifiers RobOS does not set up for you. Set `classifier_type` and its settings there yourself:

- `oss_classifier` sends the decision to an outside routing model (Jev, Laya, Bespoke Nimble or Databricks `ai_decide`) through `opensource_classifier_config`. Those are hosted services with their own keys.
- `custom` runs your own Python classifier through `classifier_plugin`, a dotted path to a `ClassifierPlugin` instance. Put the module in `~/.config/robos/model-router/`, which is the proxy's working directory.
- `llm_v2` forecasts success for both models in one judge call. LiteLLM marks it experimental and meant for evaluation, and it needs model profiles and calibration data.

**Which one to pick.** Start with `heuristic`: it is free and predictable. If the [calls per model](#read-the-savings) table shows hard work landing on the small model, and tasks escalating after failing there, try `heuristic_v2`, which still costs nothing. Move to `heuristic_first` or `hybrid` when a judge model is worth paying for on the unclear cases only. `llm` and `capability` pay for a judge on every call, which in a coding agent means dozens of extra calls per task. Compare each change against the random baseline before you keep it.

Each classifier on this list started and routed requests through a real LiteLLM 1.113.5 proxy in the RobOS tests. The LiteLLM [complexity router README](https://github.com/BerriAI/litellm/tree/main/litellm/router_strategy/complexity_router){: target="_blank" rel="noopener" } documents every setting.

### Read the savings

The Model router page in RobOS Agents and `model-router.js report` show two tables.

**Cost per passing task** groups tasks by assignment and counts a task's attempts together. Run some tasks with **Routing policy** and some with **Random small or large**, then compare the rows. If the policy is not cheaper per passing task than the random baseline, change the models before you change the rules.

**Calls per model** shows how much of the work LiteLLM gave each model. This is the number that explains the bill: in the sample above, the small model answered four calls in five.

```text
assignment  tasks  passed  pass rate  escalated  input tok  output tok  cached tok  cost USD  USD per passing task  avg s
policy      2      2       100%       1          133000     9800        0           0.2800    0.1400                0.0
random      2      1       50%        0          88000      6500        0           0.2200    0.2200                0.0

Calls per model (LiteLLM engine):
  anthropic/claude-haiku-5-5               34 calls   79%  71400 in / 6120 out  $0.0102
  anthropic/claude-sonnet-5-5               9 calls   21%  46800 in / 5760 out  $0.1512
```

Costs come from LiteLLM's price list for each model it called, not from Claude Code, which only sees the router's model names.

### Without LiteLLM: the rules engine

When LiteLLM is not installed or has no API key, the Model router uses its built-in rules engine instead. It works with the CLIs you are already signed in to and needs no API keys, but it picks one agent and one model for the whole task:

- It builds a two-model roster from the signed-in agents, preferring Claude Code (Haiku small, Sonnet large), then GitHub Copilot, Codex and AGY. Set `roster` in the policy file to choose, for example `{ "small": { "agent": "copilot", "model": "gpt-5-mini" }, "large": { "agent": "claude", "model": "sonnet" } }`.
- Plans and prompts that mention hard topics (such as "architecture" or "race condition") or run over 12,000 characters start on the large model; the rest start on the small one. Change these with `routes` and `hard`.
- Failures escalate once, exactly as with LiteLLM. An optional `advisor` (for example `{ "model": "opus" }`) passes `--advisor` to Claude Code tiers so the cheaper model can consult a stronger one at decision points.
- Token counts and costs are recorded for Claude Code and Codex. GitHub Copilot and AGY runs record pass or fail and time only.

![The Model router page with the rules engine in use because LiteLLM is not installed: an Install LiteLLM button, and a policy with Claude Haiku as the small tier and Claude Sonnet as the large tier]({{ '/assets/images/screenshots/model-router-rules-engine.png' | relative_url }})
{: .robos-zoomable-img }

*The same page without LiteLLM. Look at **Why**, which says LiteLLM is not installed, and the **Install LiteLLM** button under it.*

### Limits

- The LiteLLM engine drives Claude Code. Codex, Copilot and AGY are used only by the rules engine.
- LiteLLM's default classifier scores the words of a request, not the state of your repository, so it can misjudge a short request that is hard. The escalation step and the random baseline are there to catch that.
- Switching models between calls re-reads context on the new model, because prompt caches belong to one model (see [What the evidence says](#what-the-evidence-says-and-what-it-doesnt)). LiteLLM has an optional `cache_aware_routing` setting for this; pass it in `litellm.complexityRouter`.
- There is no fan-out of many parallel workers yet; the router runs one attempt at a time.
- The Tier 1, 2 and 3 fields in RobOS Preferences are separate and still unused. See [Agent tiers]({{ site.baseurl }}{% link agent-tiers.md %}).

## Measure it yourself

For a talk or an internal decision, measure on your own tasks instead of quoting vendor numbers.

1. **Pick 20 to 50 real tasks with a pass/fail check,** such as closed issues with tests, or KGraph nodes with SHACL shapes. Freeze the repository state for each.
2. **Run each task under several arms:** the frontier model alone, the small model alone, a random 50/50 choice between the two, a cascade (small, escalate on test failure), small plus advisor, and a vendor router such as Copilot Fusion at Standard and Max. The RobOS Model router runs most of these from its Model field and policy (Always large, Always small, Random, and Routing policy, where LiteLLM routes each call and a `verify` command drives escalation) and logs them all to one ledger.
3. **Record for every run:** pass or fail, input, output and cached tokens, cost at list prices, wall-clock time, and how often each arm escalated.
4. **Report cost per passing task,** not cost per task. A cheap arm that fails half the time is not cheap.
5. **Compare every router to the random pair.** If a router does not beat it, the roster is doing the work.
6. **Run at least three times** and report the spread. Agent runs vary a lot from run to run.
7. **Watch for traps:** cache resets when models switch, side effects left by discarded drafts, and parallel workers that each re-read the same context.

## Related

- [Agent tiers]({{ site.baseurl }}{% link agent-tiers.md %}): the tier settings and how tasks reach an agent CLI.
- [AI agents and API mode]({{ site.baseurl }}{% link ai-providers.md %}): the CLIs RobOS runs and the optional API mode with local models.
- [The Skill Commons]({{ '/commons/' | relative_url }}): a small, growing catalog of verified pieces to reuse, so small local models can do the assembling.

## Sources

- GitHub Docs, [About GitHub Copilot Fusion](https://docs.github.com/en/copilot/concepts/models/copilot-fusion){: target="_blank" rel="noopener" } and [Auto model selection](https://docs.github.com/en/copilot/concepts/models/auto-model-selection){: target="_blank" rel="noopener" }
- GitHub Changelog, [Copilot Fusion updates](https://blog.github.com/changelog/2026-11-17-github-copilot-fusion-updates-more-availability-benchmarks-and-models/){: target="_blank" rel="noopener" }, November 17, 2026
- GitHub Blog, [GitHub Copilot is moving to usage-based billing](https://github.blog/news-insights/company-news/github-copilot-is-moving-to-usage-based-billing/){: target="_blank" rel="noopener" }
- Artificial Analysis, [GitHub Copilot Fusion orchestrates Anthropic and OpenAI models](https://artificialanalysis.ai/articles/github-copilot-fusion-orchestrates-anthropic-and-openai-models-to-balance-performance-and-cost){: target="_blank" rel="noopener" }, October 2026
- Anthropic, [The advisor strategy](https://claude.com/resources/articles/the-advisor-strategy){: target="_blank" rel="noopener" } and [How we built our multi-agent research system](https://www.anthropic.com/engineering/multi-agent-research-system){: target="_blank" rel="noopener" }
- Claude Code docs, [Escalate hard decisions with the advisor tool](https://code.claude.com/docs/en/advisor){: target="_blank" rel="noopener" }
- Chen, Zaharia and Zou, [FrugalGPT](https://arxiv.org/abs/2305.05176){: target="_blank" rel="noopener" }, 2023
- Ong et al., [RouteLLM](https://sky.cs.berkeley.edu/project/routellm/){: target="_blank" rel="noopener" }, 2024
- Belcak et al., [Small Language Models are the Future of Agentic AI](https://arxiv.org/abs/2506.02153){: target="_blank" rel="noopener" }, NVIDIA, 2025
- Wang et al., [Dynamic LLM Routers are Often Misguided](https://arxiv.org/abs/2610.02762){: target="_blank" rel="noopener" }, Fastino Labs, 2026
- LiteLLM, [Auto Router with Claude Code](https://docs.litellm.ai/docs/tutorials/claude_code_autorouter){: target="_blank" rel="noopener" } and the [LiteLLM repository](https://github.com/BerriAI/litellm){: target="_blank" rel="noopener" }
- vLLM project, [vLLM Semantic Router v0.5](https://vllm.ai/blog/2026-12-02-v0.5-vllm-sr-ariadne-release){: target="_blank" rel="noopener" }, December 2026
