---
name: hoaac-collect
description: Copy every message a person typed in Codex and Claude Code sessions about a piece into a HOAAC record (hoaac.json), with local paths, email addresses and keys removed. Use it to gather the prompts behind a document.
---

# Collect the prompts

Needs Node.js 18 or later. The script only reads files on this computer and sends nothing anywhere.

## Input

`$ARGUMENTS`: the piece, or words that come up in its conversations.

## Procedure

`collect.cjs` is in this skill's `scripts` folder.

1. Find the sessions:

   ```
   node scripts/collect.cjs find "the title" "a word from it"
   ```

2. Show the person the list and ask which sessions belong. Ask about conversations held elsewhere, too.
3. Add them. A new record needs a title and an author:

   ```
   node scripts/collect.cjs add --record hoaac.json --title "My guide" --author "Sam Lee" --session 01a298a1
   ```

   Use `--since` and `--until` when only part of a session is about the piece. Running it again adds only new messages.
4. Read every message in the record. Remove private things the script can't recognize, such as other people's names or a customer's data, by replacing them with words in square brackets. Add each to `removed`, for example `"customer name": 2`.
5. Write what is missing into `missing`, in full sentences that readers will see.

## Rules

- Don't correct spelling, soften language or leave out messages that look bad. If the person wants a message out, take it out and say so in `missing`.
- A chat in an app that keeps no local log can be added by hand, in the same shape as the other messages. Name the app in `sources`.

## Done when

- The person has read the messages and is fine with publishing them.
