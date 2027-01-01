---
title: "kgraphit"
package: kgraphit
category: code-review
component_type: component
icon: kgraphit.png
landing: /kgraphit/
summary: "Version control, builds and hosting for repositories that hold contracts instead of source code: a git-like client, a Bazel-like builder and a Gitea-like forge."
description: "Package reference for kgraphit (packages/kgraphit): the kgraphit, kgbuild, kgworker and kgforge commands, the layout of a .kgraph repository, the petstore example, and what is not built yet."
permalink: /kgraphit/reference/
---

> See it working at [`/kgraphit/`]({{ '/kgraphit/' | relative_url }}), or [try the petstore in your browser]({{ '/kgraphit/petstore/' | relative_url }}).

`packages/kgraphit` holds the commands for repositories that contain contracts and no program source. They are plain Node.js with nothing to install. Keep the contract in Git, on any host. [Three commands](#in-git) add what Git lacks: merges by clause, proof that a change was tested, and reviews that stay with it.

| Command | Think of it as | What it does |
|---|---|---|
| `kgraphit` | git | Commits, branches, merges, clones and pushes clauses instead of lines |
| `kgbuild` | Bazel | Derives the build graph from the contract, compiles it, runs specs in a sandbox and caches the results |
| `kgworker` | a Bazel cluster | Builds and tests for others over the Remote Execution API, and shares the results |
| `kgforge` | Gitea | Hosts repositories with a web UI for browsing, comparing, proposing and merging |

## Try the petstore

You need Node.js 22.13 or newer.

```bash
cd packages/kgraphit/examples/petstore
node ../../bin/kgbuild.js test
node ../../bin/kgbuild.js run
```

The second command starts a shop at `http://127.0.0.1:8080`. Its data model, rules, HTTP API, screens and tests all come from the files in `.kgraph/`. To watch two people work on it through a forge, including a merge conflict and a proposal, run `npm run demo` in `packages/kgraphit`.

To put a contract's app on any web server, run `kgbuild export <folder>`. The files need no server of their own: the app runs in the visitor's tab and keeps its data there.

## The layout of a repository

| Folder in `.kgraph/` | Holds |
|---|---|
| `domain/` | Entities, enums, lifecycles and starting data |
| `contracts/` | Interfaces in WIT, and their HTTP addresses |
| `behavior/` | The steps of each operation |
| `policy/` | The capabilities each module is granted |
| `wiring/` | Modules, and the app made of them |
| `ui/` | Theme, words, screens and pictures |
| `specs/` | Gherkin scenarios |
| `reviews/` | The review of each change |

Next to it, `.kgraphit/` holds the clone's history and `kgraphit-out/` holds everything derived. Neither is versioned.

## In Git

A kGraphIT repository is a Git repository with a contract in it. Git on its own leaves three problems open once people and agents change a contract together:

1. **Git compares lines, and a contract is made of clauses.** Two people who add something in the same place get a conflict. `kgraphit git setup` has Git [merge by clause](#merge-by-clause).
2. **A commit does not show that it was tested.** So the host runs everything again in CI. `kgraphit git trust` has `kgbuild test` leave [a signed receipt](#receipts-instead-of-ci) that your host can check.
3. **The review is on the host, not in the repository.** So the next agent raises what was settled before. `kgraphit review` keeps [the review](#reviews) in the change.

You can add them one at a time. `kgraphit check`, `fmt`, `diff`, `show`, `log <clause>`, `semver` and `kgbuild affected <commit>` read the contract from Git as well. For everything else, use Git. Have it ignore `kgraphit-out/`.

### Receipts instead of CI

```
kgraphit git trust      # once: whose receipts count. Commit the file, and get it onto main
kgbuild test            # from now on, leaves a signed receipt to commit with the change
kgraphit git verify --against origin/main
```

- The receipt is a small file in `.kgraph/.proof/`. It names the contract by its content, so it still counts after a squash or a rebase that leaves the contract the same.
- `git verify` is for your Git host. It reads commits, and builds, tests and runs nothing. It wants a receipt that covers every spec, from somebody the target branch trusts, and it wants the change to contain the latest target.
- To add somebody, they run `kgraphit git trust` and send you the line it prints. Only a person on the list can change the list.
- **On GitHub**, copy [this workflow](https://github.com/nddipiazza/robos/blob/main/packages/kgraphit/examples/git-hosts/github-check.yml), require its check, and require branches to be up to date. **On your own Git server**, use [this hook](https://github.com/nddipiazza/robos/blob/main/packages/kgraphit/examples/git-hosts/pre-receive). With `--review`, they also wait for a finished review.
- It judges the contract only. Source code next to it still needs its own tests.

### Merge by clause

```bash
kgraphit git setup
```

Run it in the Git repository and commit the `.gitattributes` file it writes. Everyone runs it once in their own clone, because Git does not take programs from a commit. A clone without it merges by line, as before.

- `git merge`, `rebase`, `cherry-pick`, `revert` and `stash` then merge `.jsonld`, `.wit` and `.feature` files by clause.
- When both sides changed the same clause, Git stops, says which properties each side changed, and puts its usual conflict markers around that clause only. `kgbuild` refuses a file that still has them.
- `git diff`, `git show` and `git log -p` compare clauses, so order and indentation are no difference. To make a patch file, use `git diff --no-textconv`.
- A merged file is written in the layout of `kgraphit fmt`.
- If a file cannot be read as a contract, Git merges it by line.
- Git hosts do not run it. When a pull request shows a conflict, merge its target into the branch on your machine and push.

`kgraphit git setup --undo` takes it out again.

### Without Git

`kgraphit init` makes a native repository, and `kgforge` hosts it. Its history is made of clauses, receipts go along with `kgraphit push`, and proposals show clauses, components and version numbers. Use it if you want to host everything yourself. You do not need it for anything above.

It has no rebase, stash or cherry-pick. Git history is not imported, tools made for Git do not know `kgraphit`, and source code is refused. The contract is the same files in both. To go back, commit them to Git.

## Sources

A clause can name the ticket, law, standard or conversation it is based on: `"source": "..."` in `.jsonld`, `// source: ...` in `.wit`, `# source: ...` in `.feature`. A clause without one takes it from the clause it serves. `kgraphit log <clause>` shows the source, and also takes a step named in an error, like `petstore:orders/place#hold-pet`. `kgraphit check --sources` lists the clauses that lead to none. Sources are left out of the program and the receipt.

## Reviews

`kgraphit review` shows what earlier reviewers of a change were asked, what they checked, what they found and what is left. `start`, `verify`, `issue`, `confirm`, `decide`, `reopen` and `finish` add to it, and `kgraphit review help` explains each. The review is versioned with the change in `.kgraph/reviews/`, in Git and in a native repository. `kgforge` shows it on the proposal. It does not affect the receipt or the build. Agents use the `kgraphit-review` skill.

## Web UI

Screens are contracts made from a fixed set of components. Forms are derived from the operation they run. The compiler refuses a screen with a dead link, an error nobody wrote words for, a list with no empty state, a missing value shown as if it were there, or text below 4.5:1 contrast.

## Remote builds

Run `kgworker serve` on any machine, then `kgbuild test --remote grpc://<address>:8980`. Workers make every component and run every spec, and anyone who asks for the same result again gets it from the shared cache. `kgbuild` speaks the Remote Execution API (REAPI v2) and takes an instance name, platform properties and a credential helper for clusters that need them.

## Skill Commons

`kgbuild commons search`, `show` and `add` find a tested tool and link it to a module. The public catalog is at [`/commons/`]({{ '/commons/' | relative_url }}), where you can try each tool. `kgbuild commons new`, `check` and `publish` are for making your own.

## AI agents

`kgraphit skills` copies the agent skills into a contract repository. Start with `kgraphit-start` for a new app, or `kgraphit-change` to change one.

## Limits

JavaScript is the only compile mode. Native and WebAssembly output, Testcontainers, and logins in generated apps are not built. Remote builds have been tested with `kgworker`, and not yet with a large cluster. A signed receipt shows that a known person claims the specs passed; nobody runs them again. The GitHub workflow's commands are tested, but not yet on GitHub itself. The [package README](https://github.com/nddipiazza/robos/tree/main/packages/kgraphit/README.md) has the full list, the commands and the contract language.

## Validation

Run `npm test` from `packages/kgraphit`.
