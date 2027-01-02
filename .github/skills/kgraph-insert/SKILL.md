---
name: kgraph-insert
description: Propose a new architectural node (Microservice, Database, MessageBroker, App, etc.) for the Knowledge Graph, with checked evidence, for review before it is applied.
---

# Knowledge Graph Insert (`kgraph-insert`)

Propose a new architectural entity. Its shape, references and evidence are checked first, and `kgraph apply` then writes it to `.robos/kgraphs/<pkg>/package.jsonld`.

## When to Use
- Registering a newly scaffolded microservice, frontend application, database, or message broker.
- Adding a new API contract (OpenAPI 3.1 YAML, Protobuf gRPC stub, or GraphQL schema).
- Registering Model Context Protocol (MCP) servers or AI agent personas.

## Execution
```bash
# Propose a node from a JSON file that includes its evidence
node packages/robos-graph/bin/kgraph-cli.js insert --file ./new-service.json

# Accept it, with the path that insert printed
node packages/robos-graph/bin/kgraph-cli.js apply --file <proposal>
```

Pass `--graph-root /path/to/workspace` (or set `ROBOS_GRAPH_ROOT`) on every command.

The command shows the change, saves a proposal and prints the `apply` command. **The graph has not changed yet.** Show the change to the user, and run `apply` only within the scope they authorized.

New facts need `robos:evidence`: repository, path, line, revision and SHA-256. Each citation is compared with the real file, and a wrong one is refused. Do not invent a citation to get past this. If nothing can be cited, tell the user; `--allow-uncited` is their decision, and so is `--allow-unverified` when the repository is not on this machine.
