---
name: hoaac-publish
description: Put a HOAAC record inside a finished HTML document. Adds a label to every section, the author's notes beside the passages they changed, and a "Prove human origins" button that opens every prompt. Use it after hoaac-collect, hoaac-trace and hoaac-review, and for each new edition.
---

# Put the proof in the document

Needs Node.js 18 or later. The result is one HTML file that loads nothing from elsewhere.

## Input

`$ARGUMENTS`: the HTML document.

## Procedure

`publish.cjs` is in this skill's `scripts` folder.

1. Choose the place for the main button and put `<!-- hoaac:button -->` there, near the title. Without it, the button goes to the top of the page.
2. Run it:

   ```
   node scripts/publish.cjs guide.html --record hoaac.json --commits https://github.com/you/guide/commit/
   ```

   Run it again after each change. It replaces what it added before. A site generator can call `inject(html, record)` from the script instead.
3. If it says the page no longer contains a passage, pick new words for that note with `hoaac-trace`.
4. Open the page. Check the button, one section's prompts, a note shown in place, a phone-sized window, and printing if the piece is also a PDF.
5. Show it to the person. Publishing it is their decision.

## Rules

- The button stays in the document itself. Don't move the prompts to another page.
- `#proof` at the end of the document's address opens the prompts. Share that link when somebody asks for proof.

## Done when

- The person has seen the page with the prompts open and agreed to publish it.
