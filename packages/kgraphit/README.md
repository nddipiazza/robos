# kgraphit

Version control, builds and hosting for repositories that hold **contracts instead of source code**.

A kgraphit repository says what a system is: its data, its interfaces, its rules, its screens and the
promises it must keep. The program is derived from that, the way object files are derived from C. Nobody
commits it and nobody reviews it.

| Tool | Think of it as | What it does |
|---|---|---|
| `kgraphit` | git | Commits, branches, merges, clones, pushes. The unit is a clause, not a line. |
| `kgbuild` | Bazel | Works out the build graph from the contract, builds, tests in a sandbox, caches. |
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

To see all three tools working together (two people, a merge conflict, a proposal), run `npm run demo`.
It uses a temporary folder and cleans up after itself.

`npm link` puts `kgraphit`, `kgbuild` and `kgforge` on your PATH. The rest of this page assumes that.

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

Anything the steps cannot express belongs in a **skill**: a small, pure, tested function from the Skill Commons
(`commons/`), pinned by digest in `kgraph.lock`. Skills are the only hand-written logic, and they live outside your
repository.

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

### Where it differs from git

- **Merging** compares clauses. Two people can edit the same file and never notice. If both change the same clause,
  you see both changes and decide with `kgraphit resolve <clause> --ours | --theirs | --edited`. Files never contain
  conflict markers, so they stay valid.
- **Versions** follow from the diff. `kgraphit semver` works out the next number.
- **There is no rebase**, and a protected branch on a forge cannot have its history rewritten.

### Receipts instead of CI

When every spec passes, `kgbuild test` signs a receipt with your key. It names the contract by its content, the
toolchain, and each spec's result. `kgraphit push` sends it along. A protected branch on the forge takes a contract
only with a valid receipt from a member, covering every spec, made with the locked toolchain.

Two proposals that each pass alone can still break together. So a proposal must contain the target branch before it
can merge, and the combination needs its own receipt.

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

## Hosting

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

- **Native mode**, WebAssembly, remote execution and a shared remote cache. The cache is on your machine.
- **Real infrastructure in specs.** There is no Testcontainers support. The store is in memory, with an optional JSON
  file, which suits a demo and not production.
- **People in the generated app.** There are no logins or roles, so anyone who can open the petstore can use its
  shop screens.
- **Proof against a dishonest member.** A receipt shows that a known member *claims* the specs passed. The forge checks
  the signature and coverage, and does not run anything again.
- **Full RDF semantics.** Contracts are JSON-LD in a fixed shape, hashed as sorted JSON. They are not canonicalized as
  RDF (RDFC-1.0), so equal graphs written in different JSON-LD forms count as different.
- **A public Skill Commons.** There is one skill, in this folder.
- **Every kind of screen.** No file uploads, charts, maps or custom components.
- **Other platforms are untested.** So far it has been run on Windows with Node.js 26 only. Nothing in it is meant to be
  specific to either.

## Inside this package

```
bin/          the three commands
lib/core/     clauses, objects, commits, diff, merge, keys, remotes
lib/graph/    reading contracts: expressions, WIT, Gherkin, the model, skills
lib/build/    checking and compiling: behavior, screens, targets, the engine
lib/forge/    the web service
toolchain/js/ the runtime that JavaScript bundles include
commons/      skills
examples/     the petstore, and the demo
tests/        npm test
```

After changing `toolchain/`, `lib/graph/` or `lib/build/`, run `kgbuild lock` in `examples/petstore`. The petstore pins
the toolchain and refuses to build with another one.
