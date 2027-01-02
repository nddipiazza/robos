---
name: hoaac-trace
description: Tie each message in a HOAAC record to the section it is about, the commit it led to and the text before and after. Use it after hoaac-collect.
---

# Trace prompts to changes

Needs Node.js 18 or later and Git. Run it inside the repository that holds the piece.

## Input

`$ARGUMENTS`: the record, if it isn't `hoaac.json`.

## Procedure

`trace.cjs` is in this skill's `scripts` folder. The record needs its sections first: see step 1 of `hoaac-review`.

1. List each message with the commits that came soon after:

   ```
   node scripts/trace.cjs suggest --record hoaac.json --path docs/guide
   ```

2. For each message, read the commit (`git show`) and decide whether it does what the message asked. A commit that only came next is not a result.
3. Write the links that hold into a file:

   ```json
   {
     "3ff97984": {
       "sections": ["moving-the-camera"],
       "commit": "046e28ab",
       "file": "docs/guide/camera.md",
       "passage": "Godot calls _process() once per frame"
     }
   }
   ```

   `file` makes the script take the text before and after from the commit. `passage` is a few words that stand in the finished piece today; the note appears beside them.
4. Apply them: `node scripts/trace.cjs apply links.json --record hoaac.json`. It fails when a commit isn't public or is older than its message.

## Rules

- A message without a result stays in the record without a link. Most questions have none.
- When you are not sure, leave the link out.

## Done when

- `node scripts/trace.cjs check` reports no problems.
