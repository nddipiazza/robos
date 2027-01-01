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

`packages/kgraphit` holds the commands for repositories that contain contracts and no program source. They are plain Node.js with nothing to install. Keep a contract in Git to start with. [A native repository](#git-or-native) solves two problems that Git leaves open.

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

## Git or native

Start with Git. It holds a contract as well as any other text files, and `kgbuild` works there. Three problems are left once people and agents change a contract together:

1. **Git compares lines, and a contract is made of clauses.** Two people who add something in the same place get a conflict. [One command](#merge-by-clause-in-git) solves this in Git.
2. **A commit does not show that it was tested.** So the host runs everything again in CI. A native repository sends a signed receipt with the push, and a protected branch takes nothing without one.
3. **The review is on the host, not in the repository.** So the next agent raises what was settled before. A native repository keeps the review with the change.

Pick a native repository for problems 2 and 3, when it holds only a contract and agents write and review many of the changes. Otherwise stay on Git. Nothing in Git rules out receipts and reviews, but today only the native repository has them.

Leaving GitHub is a separate choice. Building and testing need no hosted service in either.

| | In a Git repository | In a native kGraphIT repository |
|---|---|---|
| Hosted on | GitHub, Gitea or any other Git host | `kgforge` |
| Build, test, run, export | `kgbuild` | `kgbuild` |
| Diffs and merges | By clause, after `kgraphit git setup` | By clause |
| The host's merge button | Merges by line | Takes a branch that already contains the target |
| Version numbers | Yours to work out | `kgraphit semver` |
| Reviews | Your Git host's | `kgraphit review`, kept with the change |
| What lets a change in | Your pipeline, running `kgbuild test` | A signed receipt |
| Tell Git to ignore | `kgraphit-out/` | Also `.kgraphit/`, if both share a folder |

### Merge by clause in Git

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

### Try the native one

Run `kgraphit init` next to `.git`. While you use both you commit to each, and they do not follow each other's branches. To go back, commit the same files to Git.

A native repository has no rebase, stash or cherry-pick. Git history is not imported, tools made for Git do not know `kgraphit`, and source code is refused, so that stays in Git.

## Sources

A clause can name the ticket, law, standard or conversation it is based on: `"source": "..."` in `.jsonld`, `// source: ...` in `.wit`, `# source: ...` in `.feature`. A clause without one takes it from the clause it serves. `kgraphit log <clause>` shows the source, and also takes a step named in an error, like `petstore:orders/place#hold-pet`. `kgraphit check --sources` lists the clauses that lead to none. Sources are left out of the program and the receipt.

## Reviews

`kgraphit review` shows what earlier reviewers of a change were asked, what they checked, what they found and what is left. `start`, `verify`, `issue`, `confirm`, `decide`, `reopen` and `finish` add to it, and `kgraphit review help` explains each. The review is versioned with the change in `.kgraph/reviews/` and shown on the proposal. It does not affect the receipt or the build. Agents use the `kgraphit-review` skill.

## Web UI

Screens are contracts made from a fixed set of components. Forms are derived from the operation they run. The compiler refuses a screen with a dead link, an error nobody wrote words for, a list with no empty state, a missing value shown as if it were there, or text below 4.5:1 contrast.

## Remote builds

Run `kgworker serve` on any machine, then `kgbuild test --remote grpc://<address>:8980`. Workers make every component and run every spec, and anyone who asks for the same result again gets it from the shared cache. `kgbuild` speaks the Remote Execution API (REAPI v2) and takes an instance name, platform properties and a credential helper for clusters that need them.

## Skill Commons

`kgbuild commons search`, `show` and `add` find a tested tool and link it to a module. The public catalog is at [`/commons/`]({{ '/commons/' | relative_url }}), where you can try each tool. `kgbuild commons new`, `check` and `publish` are for making your own.

## AI agents

`kgraphit skills` copies the agent skills into a contract repository. Start with `kgraphit-change`.

## Limits

JavaScript is the only compile mode. Native and WebAssembly output, Testcontainers, and logins in generated apps are not built. Remote builds have been tested with `kgworker`, and not yet with a large cluster. A signed receipt shows that a known member claims the specs passed; the forge does not run them again. The [package README](https://github.com/nddipiazza/robos/tree/main/packages/kgraphit/README.md) has the full list, the commands and the contract language.

## Validation

Run `npm test` from `packages/kgraphit`.
