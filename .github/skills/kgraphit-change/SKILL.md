---
name: kgraphit-change
description: Add or change a feature in a kgraphit repository (a folder with .kgraph/), where the program is derived from contracts. Start here; it says which clauses to touch, in what order, and how to prove the result.
---

# Change a kgraphit repository

The contract in `.kgraph/` is the only thing you edit. The program is made from it by `kgbuild`. Never edit `kgraphit-out/`, and never add source code: it is refused. If there is no `.kgraph/` yet, use `kgraphit-start`.

## Input

`$ARGUMENTS`: what should be different for the people who use the app.

## Procedure

1. Read `.kgraph/specs/` (what is promised), then `.kgraph/behavior/` (how), then only the files the request touches.
2. Write the promise first: one scenario in `specs/` that fails today. Use `kgraphit-spec`. If you were given a ticket, a document or a link, name it as the source of what you add (see below).
3. Change the clauses that make it true, in this order. Skip what the request does not need.

   | Need | Files | Skill |
   |---|---|---|
   | New data, a status, a limit | `domain/` | `kgraphit-entity` |
   | New question or action | `contracts/*.wit`, `behavior/`, `policy/`, `contracts/http.jsonld` | `kgraphit-operation` |
   | A calculation the steps cannot express | `wiring/`, `kgraph.lock` | `kgraphit-commons` |
   | Something to see or press | `ui/` | `kgraphit-screen` |

4. Run `kgbuild test`. Every problem names a clause and the place in it, like `petstore:orders/place#create`, and says what would be accepted. Fix the first one, then run it again. A clause can cause several messages.
5. Run `kgraphit fmt` and `kgraphit diff`. Every clause in the diff must be needed for the request.
6. If the branch has a review (`kgraphit review`), answer what it left open. See "Answering a review" in `kgraphit-review`.

## In a Git repository

A folder with `.kgraph/` and no `.kgraphit/` is kept in Git. The steps above are the same, with these differences:

- Use Git for branches, commits and pushes. `kgraphit check`, `fmt`, `diff`, `show`, `log <clause>`, `semver` and `review` work here too.
- If `.kgraph/.proof/signers.json` exists, `kgbuild test` leaves a receipt in `.kgraph/.proof/`. Commit it with the change, and test again after every later change to the contract. If it says the receipt does not count, tell the person you work for. Never edit anything in `.proof/`.
- Run `kgraphit git setup` once in the clone if `git config merge.kgraphit.driver` prints nothing. Git then merges by clause.
- After a conflict, edit the clause between the markers so that it keeps what both sides meant, remove the markers, and run `kgbuild test` before you commit.

## Where a clause comes from

| In | Write |
|---|---|
| `.feature` | `# source: Ticket 41 https://tracker.example/41` directly above the scenario |
| `.wit` | `// source: ...` on a line above the function or type |
| `.jsonld` | `"source": "..."` on the node |

- Put it on the scenario and on the function in `contracts/`. The operation, its address, its policy and starting data take it from there.
- `kgraphit log <clause>` shows the source of a clause. Read it before you change what the clause promises.
- Name only what you were given or have read. Never guess a source or make up a link: no source is better than a wrong one. Leave out personal data.

## Rules

- Copy the shape of a neighboring clause of the same `@type`, then change it.
- Do not weaken or delete a scenario to make the build pass. If the request contradicts a promise, stop and say which one.
- `"@id"` never changes once it is in use. It is the clause's name in history, reviews and errors.
- Unknown keys are errors, so a guess is found at once. Read the message; it lists what is allowed.

## Done when

- `kgbuild test` ends with `specs passed` and prints a receipt, unless the contract is in Git and has no `signers.json`.
- The new scenario is in the output, and it failed before your change.
- If the repository has a version tag, `kgraphit semver` agrees with what you meant: a major change breaks somebody.
