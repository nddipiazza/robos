---
name: kgraphit-commons
description: Use a tested tool from the Skill Commons in a kgraphit contract, for a calculation the steps cannot express (dates, percentages, typo-tolerant search, distance). Find it, link it, call it.
---

# Use a tool from the Commons

Do not work the logic out yourself. The Commons holds small functions that already have a contract, examples and tests. You choose one and call it by name.

## Input

`$ARGUMENTS`: what has to be calculated.

## Procedure

1. Find it. Use plain words for the problem.

   ```bash
   kgbuild commons search typo search
   ```

   ```
   commons:fuzzy-match@1.0.0  Search that forgives typos: ...
       fuzzy.matches(string, string) -> bool  Is every word of the query in the text, give or take a typo?
   ```

2. Read its examples and compare them with the request. They are the tool's promises.

   ```bash
   kgbuild commons show fuzzy-match
   ```

3. Link it to the module that needs it. This also pins its digest in `kgraph.lock`, even while the rest of the contract is unfinished.

   ```bash
   kgbuild commons add fuzzy-match --to petstore:module/pets
   ```

4. Call it in any expression of that module, by its short name.

   ```json
   { "id": "match", "find": "petstore:Pet", "where": "input.text == null || fuzzy.matches(it.name, input.text)", "as": "pets" }
   ```

5. If a tool is no longer called anywhere, remove it from `uses` in `wiring/` and run `kgbuild lock`.

## Rules

- An argument that may be null must be tested first.
- Money goes in and comes out as whole cents.
- Nothing fits? Say so, or make a tool with `kgraphit-tool`. Do not link one that almost fits.

## Validation

- `kgbuild test` passes, with a scenario that only passes because of the tool.
