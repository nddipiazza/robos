# kgraphit

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../../site/assets/kgraphit/logo-dark.png">
  <img src="../../site/assets/kgraphit/logo-light.png" alt="The kgraphit logo: a graph of three nodes with a branch" width="420">
</picture>

Version control, builds and hosting for repositories that hold **contracts instead of source code**.

A kgraphit repository says what a system is: its data, its interfaces, its rules, its screens and the
promises it must keep. The program is derived from that, the way object files are derived from C. Nobody
commits it and nobody reviews it.

Keep the contract in Git, on any host. [Three commands](#from-git) add what Git lacks: merges by clause, proof that a
change was tested, and reviews that stay with it.

| Tool | Think of it as | What it does |
|---|---|---|
| `kgraphit` | git | Commits, branches, merges, clones, pushes. The unit is a clause, not a line. |
| `kgbuild` | Bazel | Works out the build graph from the contract, builds, tests in a sandbox, caches. |
| `kgworker` | a Bazel cluster | Builds and tests for others, and shares the results. |
| `kgforge` | Gitea | Hosts repositories with a web UI: browse, compare, propose, merge. |

It is an early version: plain Node.js, no dependencies to install, and one compile mode (JavaScript).
[What it does not do yet](#limits) is listed below. [rowbose.com/kgraphit](https://rowbose.com/kgraphit/)
shows it working, and has the design it is growing into.

## Try it

You need Node.js 22.13 or newer. From this folder:

```bash
cd examples/petstore
node ../../bin/kgbuild.js test      # 25 scenarios, each in a sandbox
node ../../bin/kgbuild.js run       # a working shop at http://127.0.0.1:8080
```

To see the tools working together (two people, a merge conflict, a proposal), run `npm run demo`.
It uses a temporary folder and cleans up after itself.

`npm link` puts `kgraphit`, `kgbuild`, `kgworker` and `kgforge` on your PATH. The rest of this page assumes that.

## What a repository looks like

```
petstore/
├── .kgraph/                 the contract: the only thing that is versioned
│   ├── package.jsonld       name and description
│   ├── context.jsonld       what the short names mean
│   ├── domain/              what exists       entities, enums, lifecycles, starting data
│   ├── contracts/           what can be asked interfaces in WIT, and their HTTP addresses
│   ├── behavior/            how it answers    the steps of each operation
│   ├── policy/              what is allowed   capabilities granted to each module
│   ├── wiring/              what runs         modules, and the app made of them
│   ├── ui/                  what people see   theme, words, screens, pictures
│   ├── specs/               what is promised  Gherkin scenarios
│   ├── reviews/             what was checked  the review of each change
│   └── kgraph.lock          the exact toolchain and skills
├── .kgraphit/               this clone's history (like .git)
└── kgraphit-out/            everything derived (like bazel-out); delete it any time
```

New to a repository? Read `specs/` first, then `behavior/`.

Folder names are for people. The tools go by what a clause says, so moving a clause to another file changes
nothing that is built. Files that are not contracts are refused: you cannot add `server.js`.

### Clauses

Every file is a set of **clauses**, and each clause has a name that does not change:

| In | A clause is | Named like |
|---|---|---|
| `.jsonld` | a node | `petstore:Pet` |
| `.wit` | a function or type | `wit:pets/find` |
| `.feature` | a scenario | `spec:ordering/cancel-before-pickup` |
| anything else | the file | `file:README.md` |

History, diffs, merges, build errors and review comments all use these names. Renaming a file, reformatting
it or reordering its clauses is not a change.

### <a id="sources"></a>Where a clause comes from

A clause can name what it is based on: a ticket, a law, a standard, a conversation. Write a link, words, or both:

| In | Write |
|---|---|
| `.jsonld` | `"source": "Refund policy, section 2 https://example.com/refunds"`, or a list |
| `.wit` | `// source: ...` on a line above the function or type |
| `.feature` | `# source: ...` directly above the scenario, or above `Feature:` for all of them |

When the app refuses a request, the error names a clause. One command leads from there to the source:

```bash
$ kgraphit log petstore:orders/place#hold-pet
from  Swagger Petstore, POST /store/order  https://petstore3.swagger.io/  (through wit:orders/place)
```

- **You write it once.** An operation, its address and a scenario take it from the function or feature they
  serve, a policy from its module, and a lifecycle or starting data from its entity. A source can also be another clause's name.
- **`kgraphit check` counts them.** `kgraphit check --sources` lists the clauses that lead to no source, and fails if there are any.
- **The forge shows them.** A clause's page links to its source, and a proposal lists new clauses that have none.
- **They do not disturb the proof.** Sources are left out of the program, the receipt and what remote workers get, so
  noting one down builds nothing again. It is still a change: it has a history and gets reviewed.
- **Everyone who can read the repository can read them.** Leave personal data out.

### Behavior

An operation is a list of steps from a fixed set: `find`, `load`, `require`, `call`, `create`, `update`,
`transition`, `delete`, `return`. Conditions and values are small typed expressions, a subset of
[CEL](https://cel.dev).

```json
{
  "@id": "petstore:orders/place",
  "@type": "Operation",
  "implements": "orders.place",
  "steps": [
    {
      "id": "hold-pet",
      "call": "pets.reserve",
      "with": { "id": "input.petId" },
      "as": "pet",
      "else": { "not-available": "pet-not-available", "not-found": "pet-not-found" }
    },
    { "id": "create", "create": "petstore:Order", "set": { "petId": "pet.id", "total": "pet.price" }, "as": "order" },
    { "id": "done", "return": "order" }
  ]
}
```

(Shortened. The real one also sets the customer and the time.) An operation either happens completely or not at all.
The compiler refuses a contract when, for example:

- a value may be missing and nothing checks for it
- a called operation can fail in a way this one does not handle
- a module touches data it does not own, or uses a capability its policy does not grant
- something changes a status without going through the lifecycle
- a `GET` address changes data

Anything the steps cannot express belongs in a **skill**: a small, pure, tested function from the
[Skill Commons](#commons), pinned by digest in `kgraph.lock`. Skills are the only hand-written logic, and they live
outside your repository.

## The web UI

Screens are contracts too. A `Screen` has a `path`, some `state`, the `data` it reads, and a `view` made from a
fixed set of components:

`Stack` `Row` `Split` `Panel` `Card` `Section` `Heading` `Text` `Badge` `Art` `Facts` `Stat` `Button` `Link`
`Search` `Choice` `Each` `When` `Form`

There is no HTML, CSS or script to write, which lets the compiler check what usually only shows up in use:

- **Forms are derived.** `{ "is": "Form", "run": "orders.place" }` gets its inputs, labels, limits and hints from the
  operation and the entity it fills. Add a field to the contract and the form has it.
- **Every error has words.** The `Copy` clause must say something for each error a button or form can meet, and for
  each enum value shown.
- **Links lead somewhere**, and every operation a screen uses is exposed over HTTP.
- **Lists say something when empty.** `Each` requires `empty`.
- **Missing values are handled** before they are shown.
- **Colors are readable.** The `Theme` holds light and dark colors, and text contrast below 4.5:1 is an error.

Keyboard focus, labels for screen readers, loading and failure states, the back button, dark mode and small
screens are the toolchain's job, so every app gets them.

Specs can use the screens as well as the operations:

```gherkin
Scenario: Nothing matches
  Given I open "/"
  When I fill in "Search" with "dragon"
  Then I see "No pets match"
```

These run without a browser, against the same compiled screens and the same service the browser uses. That makes them
fast, but they do not check pixels.

## Working day to day

```bash
kgraphit clone https://forge.example.com/ada/petstore
cd petstore
kgraphit switch -c longer-names
#   edit .kgraph/domain/pets.jsonld
kgraphit diff                     # petstore:Pet  fields[name].maxLength  - 40  + 50
kgbuild affected main             # what this change can reach
kgbuild test                      # only what it can reach; leaves a signed receipt
kgraphit commit -a -m "Allow longer names"
kgraphit semver                   # major, minor or patch, and why
kgraphit propose -t "Allow longer names"
```

### <a id="from-git"></a>In Git

A kGraphIT repository is a Git repository with a contract in it. The petstore here lives this way. Git on its own leaves
three problems open once people and agents change a contract together:

1. **Git compares lines, and a contract is made of clauses.** Two people who add something in the same place get a
   conflict. `kgraphit git setup` has Git [merge by clause](#git-setup).
2. **A commit does not show that it was tested.** So the host runs everything again in CI. `kgraphit git trust` has
   `kgbuild test` leave [a signed receipt](#receipts-instead-of-ci) that your host can check.
3. **The review is on the host, not in the repository.** So the next agent raises what was settled before.
   `kgraphit review` keeps [the review](#reviews) in the change.

You can add them one at a time. `kgraphit check`, `fmt`, `diff`, `show`, `log <clause>`, `semver` and `kgbuild affected
<commit>` read the contract from Git as well. For everything else, use Git. Have it ignore `kgraphit-out/`.

#### <a id="git-setup"></a>Merge by clause

```bash
kgraphit git setup          # in the Git repository; --undo takes it out again
```

It writes `.gitattributes`, which you commit, and sets this clone's Git config. Everyone runs it once in their own clone,
because Git does not take programs from a commit. A clone without it merges by line, as before.

- **Merges**: `git merge`, `rebase`, `cherry-pick`, `revert` and `stash` merge `.jsonld`, `.wit` and `.feature` files by clause.
  `.md` files and `kgraph.lock` stay with Git's own merge. A merged file is written in the layout of `kgraphit fmt`.
- **Conflicts**: when both sides changed the same clause, even in different lines of it, Git stops. It says which
  properties each side changed and puts its usual markers around that clause only. `kgbuild` refuses a file that still has
  them.
- **Diffs**: `git diff`, `git show` and `git log -p` compare clauses, so order and indentation are no difference. Such a
  diff is for reading. To make a patch, use `git diff --no-textconv`.
- **When it cannot**: a file that is not a readable contract is merged by line, and Git says so. The same happens if
  `kgraphit` or Node.js was moved; run setup again.
- **On a Git host**: GitHub and others do not run it. When a pull request shows a conflict, merge its target into the branch
  on your machine and push. After that the button works.

### Receipts instead of CI

When every spec passes, `kgbuild test` signs a receipt with your key. It names the contract by its content, the toolchain,
and each spec's result. So it still counts after a squash or a rebase that leaves the contract the same.

```bash
kgraphit git trust          # once: whose receipts count. Commit the file, and get it onto main
kgbuild test                # from now on, leaves .kgraph/.proof/<graph>.json to commit with the change
kgraphit git verify --against origin/main       # what your Git host asks
```

`git verify` reads commits. It builds, tests and runs nothing. It accepts a change when:

- it has a receipt for exactly this contract, covering every spec, made with the locked toolchain;
- somebody the **target branch** trusts signed it, so a change cannot vouch for itself;
- it contains the latest target. Two changes that each pass alone can still break together, so the combination needs its
  own receipt;
- with `--review`, its [review](#reviews) is finished.

A change that leaves the contract alone needs no receipt. Source code next to the contract still needs its own tests.

**Who is trusted** is in `.kgraph/.proof/signers.json`. Somebody new runs `kgraphit git trust` and sends you the line it
prints, which holds their public key. `--remove <name>` takes a person off. Each version of the list is signed by somebody
on the version before it, so nobody can add themselves or bring back an old list.

**Where it runs**: [github-check.yml](examples/git-hosts/github-check.yml) is a workflow for GitHub. Require its check, and
require branches to be up to date. [pre-receive](examples/git-hosts/pre-receive) is a hook for a Git server of your own.

### <a id="native"></a>Without Git

`kgraphit init` makes a native repository, and a [forge](#hosting) hosts it. Use it if you want to host everything yourself.
You do not need it for anything above. The contract is the same files in both, so to go back, commit them to Git.

- **Receipts** go along with `kgraphit push`, and a protected branch on the forge asks for one in the same way.
- **Merging** compares clauses. Two people can edit the same file and never notice. If both change the same clause,
  you see both changes and decide with `kgraphit resolve <clause> --ours | --theirs | --edited`. Files never contain
  conflict markers, so they stay valid.
- **Versions** follow from the diff. `kgraphit semver` works out the next number.
- **Layout is not a change.** Reorder or reindent a file and `kgraphit diff` prints nothing.
- **There is no rebase, stash or cherry-pick**, and a protected branch on a forge cannot have its history rewritten.
- **Git history is not imported**, tools made for Git do not know `kgraphit`, and source code is refused.

## <a id="reviews"></a>Reviews that add up

Today, one agent writes a change and a second agent reviews it. Then a colleague asks a third agent, which knows nothing
about the first review and comes back with a new list. Somebody has to work out which points were settled already.

Here the review is saved with the change, in Git and in a native repository, so the next reviewer reads it first and
continues it.

```bash
kgraphit review                     # what was asked, checked, found and decided, and what is left
kgraphit review start --agent "<model>" --prompt "Review this change" --extra "Mind the rounding"
kgraphit review verify "An order adds up to the price of its pet" --on petstore:orders/place --how "spec:ordering/..."
kgraphit review issue "A sold pet can be ordered" --on petstore:orders/place --when "the pet is sold; the order is accepted"
kgraphit review decide <issue> --fixed --spec spec:ordering/... --because "..."      # or --declined
kgraphit review finish              # commits the review; push it like anything else
```

It is kept in `.kgraph/reviews/<branch>.jsonld` as four kinds of clause:

| Clause | Holds |
|---|---|
| `Review` | The change it belongs to |
| `ReviewPass` | One sitting by a person or an agent: who, which model, the prompt, special instructions, a summary |
| `ReviewPoint` | Something to verify, how it was shown to hold, and the clauses the answer depends on |
| `ReviewIssue` | Something found: when it goes wrong, who found it again, and whether it was fixed or declined and why |

- **It knows what is out of date.** Each answer and decision records the digests of its clauses. Change one of those clauses
  and that answer asks for another look. The others stand.
- **It ends.** A review is finished when somebody looked at every changed clause, every point holds and every issue is
  decided. Minor issues, and issues in clauses the change does not touch, are kept but do not hold it up.
- **Nothing is raised twice.** An issue in a clause that was discussed before is refused until the reviewer has compared
  it: `confirm` the old one, `reopen` it with what the decision missed, or say it is something else. Issues declined in
  earlier changes to the same clauses are listed too.
- **It does not disturb the proof.** Reviews are not part of the graph digest, so the receipt still counts and nothing is
  built again. They have no effect on the version either.
- **Two people can review at once.** Every entry is a clause of its own, so their reviews merge.

A proposal on the forge shows all of it, and members can raise, answer and decide there as well. The owner can tell `main`
to take only proposals whose review is finished.

## Building

```bash
kgbuild build                     # everything, into kgraphit-out/js
kgbuild test //specs:ordering
kgbuild query "rdeps(//domain:Pet)"
kgbuild run -- --port 9000 --data shop.json
kgbuild export ./site-folder      # the app as static files
kgbuild lock                      # accept a new toolchain or skill
```

There are no BUILD files. Targets come from the contract: `//domain:Pet`, `//services:pets`, `//commons:text-search`,
`//web:app`, `//app:petstore`, `//static:petstore`, `//specs:ordering`.

`kgbuild export` writes the whole app, service included, as files for any web server. It runs in the visitor's tab and
keeps its data there. The live shop at [rowbose.com/kgraphit/petstore](https://rowbose.com/kgraphit/petstore/) is made
this way each time the site is built.

A result is cached under the exact bytes that go into it, so a change that generates the same program runs nothing.
Specs run under Node's permission model: no disk writes, no child processes, no environment, and no reads outside
their own bundle.

`--mode` picks what a contract is compiled to:

| Mode | State |
|---|---|
| `js` | Works. A Node service and a browser app in plain modules, with no packages. |
| `native` | Planned. The command says so and stops. The interfaces are WIT so that WebAssembly and native code can follow. |

## Remote workers

```bash
kgworker serve                                        # on any machine
kgbuild test --remote grpc://127.0.0.1:8980           # on yours
```

With `--remote` (or `KGBUILD_REMOTE`), nothing is made or tested on your machine. Each component is an action: the
compiler, the clauses that component needs, and a command. The specs then run on what the workers made. An action that
anyone has run before is not run again.

`kgbuild` speaks the Remote Execution API (REAPI v2), as Bazel does, so it can use a cluster that speaks it too:

```bash
kgbuild test --remote grpcs://build.example.com --remote-instance main \
  --remote-properties pool=small --credential-helper my-helper
```

Credentials come from a Bazel credential helper or `KGBUILD_REMOTE_HEADER`, and are sent over `grpcs://` only. The
cluster's workers need Node.js 22.13 or newer as `node`.

`kgworker` runs Node programs from an action's own inputs and nothing else. Each gets an empty folder and Node's
permission model: no other files, no other programs, and none of the worker's environment. The network is not blocked. To
let other machines in, set `KGWORKER_TOKEN`, use `--host`, and put it behind a TLS proxy. Its cache is never pruned; delete the `--data` folder to
empty it.

In JavaScript mode your machine already knows what each component should be, so it compares the workers' output byte
for byte and refuses a difference. It takes a spec's result on the worker's word.

## <a id="commons"></a>The Skill Commons

```bash
kgbuild commons search ten percent off
kgbuild commons show percent                              # its promises, as examples
kgbuild commons add percent --to petstore:module/orders   # link it and pin its digest
```

After that, any expression in the module can say `percent.off(pet.price, 10)`. The catalog is at
[rowbose.com/commons](https://rowbose.com/commons/). It is a folder of files, and the digest in
`kgraph.lock` decides whether a download is the right one.

To add a skill, run `kgbuild commons new <name>` here, write its examples, then its code, and run `kgbuild commons check
<folder>`. The gate runs every example twice in a sandbox, refuses code that uses anything but its arguments, and refuses
a skill that gives the same answers as one that exists. Then open a pull request.

`kgbuild commons publish <folder>` writes a catalog of your own. `KGRAPHIT_COMMONS` lists catalogs, first match first.

## AI agents

`kgraphit skills` copies instructions for an agent into `.agents/skills`: one for each kind of clause,
`kgraphit-review` for reviewers, `kgraphit-start` for a new app, and `kgraphit-change` for a change to one. They are plain `SKILL.md` files, kept in `plugins/robos/skills` of the RobOS
repository. A test checks that they list the same components, steps and field types as the compiler.

## <a id="hosting"></a>Hosting

```bash
kgforge user add ada --data ./forge
kgforge serve --data ./forge      # http://127.0.0.1:3400

kgraphit login http://127.0.0.1:3400
kgraphit remote create http://127.0.0.1:3400/ada/petstore
kgraphit push
```

The forge follows Gitea's model: users, public and private repositories, members, branches, version tags, proposals with
comments, protected branches. It is new code, not a fork, because Gitea is built around git's files and lines.
A proposal page shows the changed clauses, the version bump they call for, the targets they affect, and whether the
result is proven.

It has no database: everything is files under `--data`. Its pages use no JavaScript. For use beyond your own machine,
put it behind a TLS proxy and start it with `--https`.

## <a id="limits"></a>What it does not do yet

- **Native mode** and WebAssembly.
- **Large remote clusters are untested.** Remote builds have been run with `kgworker` only. Files over about 4 MB cannot be
  sent, because the ByteStream part of the protocol is missing.
- **Real infrastructure in specs.** There is no Testcontainers support. The store is in memory, with an optional JSON
  file, which suits a demo and not production.
- **People in the generated app.** There are no logins or roles, so anyone who can open the petstore can use its
  shop screens.
- **Proof against a dishonest member.** A receipt shows that a known member *claims* the specs passed. The forge and
  `git verify` check the signature and coverage, and do not run anything again.
- **The GitHub workflow has not run on GitHub yet.** The tests run its commands against a Git server on this machine.
- **Proof that a source says what the clause says.** `kgraphit` does not open the links. Whether a clause matches its source is for
  a reviewer to judge, and a page behind a link can change.
- **Proof that a review was thorough.** A review records what somebody says they checked, and the name on it is the one
  in their configuration. The check is that every changed clause is covered, not that anybody looked hard, or that
  the reviewer is not the author.
- **Full RDF semantics.** Contracts are JSON-LD in a fixed shape, hashed as sorted JSON. They are not canonicalized as
  RDF (RDFC-1.0), so equal graphs written in different JSON-LD forms count as different.
- **Skills in other languages.** A skill is JavaScript, and a contribution goes through a pull request, not a command.
- **Every kind of screen.** No file uploads, charts, maps or custom components.
- **Other platforms are untested.** So far it has been run on Windows with Node.js 26 only. Nothing in it is meant to be
  specific to either.

## Inside this package

```
bin/          the commands
lib/core/     clauses, their sources, objects, commits, diff, merge, reviews, keys, remotes
lib/graph/    reading contracts: expressions, WIT, Gherkin, the model, skills
lib/build/    checking and compiling: behavior, screens, targets, the engine
lib/remote/   remote execution: the protocol, the client, the worker
lib/commons/  the Skill Commons: search, the gate, catalogs
lib/forge/    the web service
lib/git.js    for Git repositories: merges and diffs by clause, signers, and the check for a Git host
toolchain/js/ the runtime that JavaScript bundles include
commons/      skills
examples/     the petstore, the demo, and the checks for Git hosts
tests/        npm test
```

After changing `toolchain/`, `lib/graph/` or `lib/build/`, run `kgbuild lock` in `examples/petstore`. The petstore pins
the toolchain and refuses to build with another one.
