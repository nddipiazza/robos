---
title: "RobOS Agent Client"
package: robos-agent-client
category: "libraries"
component_type: component
permalink: /robos-agent-client/
redirect_from:
  - /apps/robos-agent-client/
summary: "RobOS Agent Client — agent CLI provider catalogs (Codex, AGY, Claude Code, GitHub Copilot), the Model router (LiteLLM-based) that routes between them, and the work-task backend invocations and runner used by Task Implementer, Dev Central and PR Review"
description: "RobOS Agent Client — agent CLI provider catalogs (Codex, AGY, Claude Code, GitHub Copilot), the Model router (LiteLLM-based) that routes between them, and the work-task backend invocations and runner used by Task Implementer, Dev Central and PR Review"
---

RobOS Agent Client — agent CLI provider catalogs (Codex, AGY, Claude Code, GitHub Copilot), the Model router (LiteLLM-based) that routes between them, and the work-task backend invocations and runner used by Task Implementer, Dev Central and PR Review


## Provider discovery and invocation

`providers.js` is the provider catalog used by the shared agent selector. It discovers coding-agent CLIs, their sign-in state and model choices for Codex, AGY (Antigravity), Claude Code and GitHub Copilot. Reading the catalog does not start a model.

`model-router.js` is the Model router, an entry in the same catalog. With `litellm.js` it runs a local [LiteLLM](https://github.com/BerriAI/litellm) proxy whose complexity router sends each Claude Code model call to a small or large model; without LiteLLM it picks one agent and model per task from a two-tier policy. Either way it escalates when an attempt or a verify command fails and logs every attempt to `~/.config/robos/model-router-ledger.jsonl`. See [Model routing](/model-routing/#use-the-robos-model-router).

`one-shot.js` provides one-shot invocation support. `lib/` contains the task backend and runner used by [Task Implementer](/task-implementer/), [Dev Central](/dev-central/) and [PR Review](/pr-review/).

For user setup and the optional direct API path, see [AI agents and API mode](/ai-providers/).

## Source

Browse [`packages/robos-agent-client`](https://github.com/nddipiazza/robos/tree/main/packages/robos-agent-client) for implementation and exports.
