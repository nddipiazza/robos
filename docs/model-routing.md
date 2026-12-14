---
title: Model routing
layout: default
parent: "Review & governance"
nav_order: 2
permalink: /model-routing.html
description: "How model routing cuts AI token spend: the routing patterns, what Copilot Fusion, Copilot Auto and the Claude advisor do today, what the research says works, why the router should be open and yours, and how to measure the savings."
---

# Model routing
{: .no_toc }

Model routing means sending each piece of AI work to the cheapest model that can do it well, and paying for a bigger model only when the work needs one. This page explains the patterns, what the AI vendors ship today, what the research says actually saves tokens, why RobOS thinks the router should be open source and owned by you, and how to measure the savings on your own work.
{: .fs-6 }

{: .important }
Status, December 2026: RobOS does not ship a **Model router** option yet. Today each RobOS app starts the agent CLI you chose, with that CLI's model. The design for an open router is in [The RobOS Model router](#the-robos-model-router-design) below, and [What RobOS does today](#what-robos-does-today) lists what you can already use.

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
- **Whoever sells the tokens should not be the only one grading how many you needed.** Vendor routers are real and do save money, but their model pool, judge and measurements sit inside the company that bills you per token. An open router lets you read the policy, mix vendors and local models, and check the savings yourself.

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
- [**LiteLLM**](https://docs.litellm.ai/){: target="_blank" rel="noopener" } is a proxy that puts many providers behind one API, which is the plumbing a cross-vendor router needs.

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
| Model pool | Models the vendor resells | Any API you have a key for, plus local models at no token cost |
| Judge | The vendor's model | Your tests, linters and schema checks first, a model only when needed |
| Logs | The vendor's usage page | Every call, model and token count on your machine |
| Proof of savings | The vendor's benchmark | Your tasks, against a random two-model baseline |

RobOS is open source and run as a community project, so it has no tokens to sell. That is the point of putting the router there.

## The extreme case: many small models, a medium model when needed

The bold version of the idea is to stop running one large model through a whole task. Instead:

1. **Break the job down.** A coordinator splits the work into narrow pieces. In RobOS that does not have to be an AI at all: a KGraph already describes the components, their tasks and how each one is verified, so the plan can come from the graph. When it does need a model, a medium model is enough.
2. **Give each piece to a small model with a small context.** A worker gets one file, one interface and one test, not the whole repository. Small context is what keeps fan-out from multiplying tokens.
3. **Check with machines first.** Tests, compilers, linters and SHACL shape validation are the judge. They cost no tokens and they do not tire.
4. **Escalate only what fails.** A piece that fails its checks twice goes to a medium model. The frontier model appears only as an advisor at real decision points, such as choosing an architecture or breaking a repeated failure.
5. **Keep what passed.** A verified piece is stored so the next job reuses it instead of generating it again. That is the [Skill Commons]({{ '/future/' | relative_url }}) idea, and it is where most of the long-run savings would come from.

When this works: the job splits into independent pieces that each have a cheap check, which describes a lot of application code. When it does not: tightly coupled changes across many files, unclear requirements, and work with no test to judge it. There the coordinator spends more tokens explaining the context to workers than one strong model would spend doing the work.

This combines Anthropic's advisor strategy (cheap models do the work, a strong model advises at decision points) with NVIDIA's argument that small models should be the default and large models the exception. What RobOS adds is the written-down context, the KGraph, that lets a small model work on a narrow piece without reading everything.

## What RobOS does today

| Part | Status |
|:---|:---|
| Choose the agent CLI per app (Codex, Antigravity, Claude Code, Copilot) | Built. See [Agent tiers]({{ site.baseurl }}{% link agent-tiers.md %}#how-tasks-reach-an-agent-cli). |
| Use the CLI's own routing | Works today. Pick Copilot and choose Auto or Copilot Fusion in Copilot, or run Claude Code with `/advisor` or a subagent `model`. RobOS passes the work through unchanged. |
| Local models for one-shot requests | Built. API mode can use Ollama; see [AI agents and API mode]({{ site.baseurl }}{% link ai-providers.md %}). |
| Tier 1, 2 and 3 model settings | Settings exist, but no app reads them. See [Agent tiers]({{ site.baseurl }}{% link agent-tiers.md %}). |
| A RobOS **Model router** that picks the model per step | Not built. Design below. |
| A per-call token and cost ledger | Not built. |

## The RobOS Model router (design)

{: .note }
This section is a design proposal for discussion. None of it is implemented, and names may change.

**Where it appears.** A **Model router** entry in the shared agent selector, next to Codex, Claude Code and Copilot, so Task Implementer, Dev Central and the one-shot features can pick it like any other agent.

**What it reads.** A policy file in the repository, reviewed like code. A first version would hold a two-model roster, because the evidence says a good pair gets most of the benefit:

```yaml
# .robos/model-router.yaml (sketch)
roster:
  small: { provider: ollama, model: qwen-coder }   # local, no API tokens
  large: { provider: anthropic, model: claude-sonnet-5-5 }
advisor: { provider: anthropic, model: claude-opus-5-5, max_calls_per_task: 3 }
routes:
  commit-message: small
  kgraph-node:    small        # SHACL validation is the judge
  implement-task: small
escalate:
  on: [tests-failed, shacl-failed, build-failed]
  after_attempts: 2
  to: large
baseline:
  random_pair_shadow: 0.1      # replay 10% of tasks on a random roster choice
```

**How it decides.** The app already knows what kind of work it is asking for, so the first router uses fixed tiers by task kind, not a prompt classifier. Escalation is driven by RobOS's own checks (tests, build, SHACL), not by a model judging a model. The advisor is optional and capped.

**What it records.** Every call's model, input, output and cached tokens, cost, and whether the result passed its checks, written locally. The report compares cost per passing task with the shadow baseline, so the router has to earn its keep.

## Measure it yourself

For a talk or an internal decision, measure on your own tasks instead of quoting vendor numbers.

1. **Pick 20 to 50 real tasks with a pass/fail check,** such as closed issues with tests, or KGraph nodes with SHACL shapes. Freeze the repository state for each.
2. **Run each task under several arms:** the frontier model alone, the small model alone, a random 50/50 choice between the two, fixed tiers, a cascade (small, escalate on test failure), small plus advisor, and a vendor router such as Copilot Fusion at Standard and Max.
3. **Record for every run:** pass or fail, input, output and cached tokens, cost at list prices, wall-clock time, and how often each arm escalated.
4. **Report cost per passing task,** not cost per task. A cheap arm that fails half the time is not cheap.
5. **Compare every router to the random pair.** If a router does not beat it, the roster is doing the work.
6. **Run at least three times** and report the spread. Agent runs vary a lot from run to run.
7. **Watch for traps:** cache resets when models switch, side effects left by discarded drafts, and parallel workers that each re-read the same context.

## Related

- [Agent tiers]({{ site.baseurl }}{% link agent-tiers.md %}): the tier settings and how tasks reach an agent CLI today.
- [AI agents and API mode]({{ site.baseurl }}{% link ai-providers.md %}): the CLIs RobOS runs and the optional API mode with local models.
- [The Skill Commons]({{ '/future/' | relative_url }}): the longer-term idea of reusing verified pieces so small local models can do the assembling.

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
- vLLM project, [vLLM Semantic Router v0.5](https://vllm.ai/blog/2026-12-02-v0.5-vllm-sr-ariadne-release){: target="_blank" rel="noopener" }, December 2026
