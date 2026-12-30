---
name: kgraphit-tool
description: Make a new tool for the kgraphit Skill Commons, a small pure function with a typed contract and examples, and get it through the admission gate so any contract can link it.
---

# Make a tool for the Commons

A tool is two files: `skill.json`, the promise, and `js.mjs`, the code that keeps it. It is the only place where kgraphit has hand-written logic.

## Input

`$ARGUMENTS`: the calculation, with a few inputs and the answers they must give.

## Procedure

1. Search first: `kgbuild commons search <words>`. The gate refuses a tool that does what another one does.
2. From the kgraphit package folder, run `kgbuild commons new loan-payment`. It makes `commons/loan-payment/1.0.0/`.
3. Write the examples in `skill.json` before the code. Each is `[[arguments], answer]`.

   ```json
   {
     "@id": "commons:percent",
     "@type": "Skill",
     "alias": "percent",
     "description": "Percentages of money in whole cents, rounded the way a till does it.",
     "functions": {
       "of": {
         "doc": "This many percent of an amount. Half a cent rounds up.",
         "params": ["money", "int"],
         "result": "money",
         "examples": [[[45000, 10], 4500], [[999, 50], 500], [[1, 10], 0], [[0, 25], 0]]
       }
     }
   }
   ```

   Types: `string`, `text`, `email`, `datetime`, `int`, `money`, `float`, `bool`, and `list<...>` of those.

4. Write `js.mjs`: one `export const` per function, with nothing imported.

   ```js
   export const of = (amount, percent) => Math.floor((amount * percent + 50) / 100);
   ```

5. Run `kgbuild commons check commons/loan-payment/1.0.0` until it says `PASSED`.
6. Offer it: open a pull request that adds the folder to `packages/kgraphit/commons/` in the RobOS repository, or run `kgbuild commons publish <folder>` to host your own catalog.

## Rules

- The same arguments always give the same answer. No clock, chance, network, files or locale. Take "now" as an argument.
- At least four examples for each function, with different answers. Include an empty value, a limit and a rounding case.
- Work out the expected answers from the definition, not by running the code.
- A published version never changes. A fix is a new version folder.

## Validation

- `kgbuild commons check` says `PASSED`.
- A contract that links the tool passes `kgbuild test`.
