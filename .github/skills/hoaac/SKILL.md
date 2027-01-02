---
name: hoaac
description: Prove the human origins of something made with AI (a post, guide, book, course or report). Gathers every prompt the person sent, ties each one to the change it led to, labels each section, and puts a "Prove human origins" button inside the finished document. Use it when somebody wants to publish AI-assisted work and show their part in it.
---

# Human Origin, AI-Assisted Content

People call a piece slop when they can't see that anybody steered it, read it or tried it. This skill puts that evidence inside the piece itself.

## Input

`$ARGUMENTS`: the finished document, or the idea for one. If neither is given, ask which piece it is.

## Procedure

Each step is a skill of its own. Read its `SKILL.md` and follow it. They sit in the folders next to this one.

1. **Nothing written yet?** Start with `hoaac-draft`. It drafts from the person's own words.
2. `hoaac-collect` copies what the person typed in Codex and Claude Code into `hoaac.json`.
3. `hoaac-trace` ties each message to the section it is about and the commit it led to.
4. `hoaac-review` records where each section started and which ones the person has really checked.
5. `hoaac-publish` puts the labels, notes, prompts and button inside the HTML document.

Keep `hoaac.json` next to the source of the piece and commit it, so the next edition starts from it.

## Rules

- The evidence goes inside the document. Never on a separate page that the document links to.
- Never add, reword or reorder a message. Private data comes out, and the record says how much.
- What is missing gets named: a conversation that wasn't found, work that left no prompts.
- Only the person can say a section is reviewed.
- Show the person the record before anything is published. Their messages were not written for an audience.

## What it proves, and what it doesn't

Prompts show who steered, tested and corrected the work. They don't show that a person typed each sentence. Logs can be edited, so public commits that came minutes after a message are the stronger evidence. Say that plainly if somebody asks.

## Done when

- The button in the published document opens every prompt.
- Every section has a label, and the person agrees with each one.
