---
name: hoaac-review
description: Record for each section of a piece whether a person or AI wrote it, and whether a person has reviewed it. A section that changes after its review goes back to pending. Use it to label sections, or when somebody says they have read or tested one.
---

# Label and review the sections

Needs Node.js 18 or later.

## Input

`$ARGUMENTS`: the page, or what the person reviewed.

## Procedure

`review.cjs` is in this skill's `scripts` folder.

1. Take the sections from the finished page. Each needs an `id`. Use `--tag` for another element than `h2`:

   ```
   node scripts/review.cjs sections guide.html --record hoaac.json
   node scripts/review.cjs file moving-the-camera camera.md --record hoaac.json
   ```

   Everything starts as AI origin, review pending.
2. Ask the person which sections they wrote. A section is **human origin** when the words are theirs and AI only fixed spelling or layout:

   ```
   node scripts/review.cjs origin why-i-built-it human --record hoaac.json
   ```

3. Ask which AI sections they have checked, and how. Write down what they did:

   ```
   node scripts/review.cjs reviewed moving-the-camera --how "Followed every step in Godot 4.8" --record hoaac.json
   ```

4. When a label sits on the title of the whole piece, give that one the count of reviewed sections, so it does not
   claim more than was checked:

   ```
   node scripts/review.cjs whole contents --record hoaac.json
   ```

5. Before each new edition, run `node scripts/review.cjs check`. A section whose file changed since its review is pending again.

## Rules

- Never mark a section reviewed on your own, and never because there are many prompts about it. The person has to say so.
- Your own check is not a human review.
- Pending is a fine thing to publish. It tells readers where to be careful.

## Done when

- Every section has a label that the person agrees with.
