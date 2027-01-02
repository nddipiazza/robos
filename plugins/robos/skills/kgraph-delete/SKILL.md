---
name: kgraph-delete
description: Propose removing a node from the Knowledge Graph, optionally with the references to it, for review before it is applied.
---

# Knowledge Graph Delete (`kgraph-delete`)

Propose removing a decommissioned application, microservice or resource node. If other nodes still refer to it, the proposal fails and names them. `--cascade` removes those references in the same proposal.

## When to Use
- Decommissioning a legacy microservice, deprecated contract, or retired database cluster.
- Pruning dangling nodes without corrupting package JSON-LD schemas.

## Execution
```bash
# Propose removing a node
node packages/robos-graph/bin/kgraph-cli.js delete "urn:robos:service:legacy-auth"

# Also remove every reference to it
node packages/robos-graph/bin/kgraph-cli.js delete "urn:robos:service:legacy-auth" --cascade

# Accept it, with the path that delete printed
node packages/robos-graph/bin/kgraph-cli.js apply --file <proposal>
```

Pass `--graph-root /path/to/workspace` (or set `ROBOS_GRAPH_ROOT`) on every command.

The command shows every node that would change, saves a proposal and prints the `apply` command. **The graph has not changed yet.** Show the list to the user, and run `apply` only within the scope they authorized.
