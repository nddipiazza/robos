# Export an edition

Edit the manuscript, diagrams, and labs on the repository's `main` branch.
The book links to source files on `main`. The setup chapter uses a Git tag so
readers can run the exercises with the game version used by their edition.

The manuscript starts at [the table of contents](table-of-contents.md). Edition
0.1.0 adds Chapter 14B on Starfall’s shaders. The expanded shader chapter adds a
first shader exercise that starts with a solid color, annotated gameplay
captures, a Material Yard for aether vents, and a guide to the game’s terrain
and weapon effects. The architecture walkthrough shows where the configuration
catalogs live and follows the game from the title screen to a battle. The
exercise checkout uses the `starfall-command-book-v0.1.0-unit-controls-checkpoints` tag.
Runnable lab resources appear under [`res://book/labs/`](labs/) in the Starfall editor.

[`hoaac.json`](hoaac.json) holds every prompt behind the book, what each one changed, and where each chapter
stands: human or AI origin, and reviewed or pending. The exporter puts it inside the HTML and PDF and stops when a
chapter changed after its review. Update it with the [hoaac skills](../../../plugins/robos/skills/hoaac/SKILL.md)
before each edition. For example, after someone has reviewed Chapter 3, run this in this folder:

```sh
node ../../../plugins/robos/skills/hoaac-review/scripts/review.cjs reviewed 03-a-battlefield-you-can-see --how "Followed every step in Godot 4.8"
```

The HTML exporter uses Node.js 22.12 or later with `marked@16.4.2` and
`mermaid@11.14.0`. PDF printing uses `playwright-core@1.61.1` and Chromium.
Install the packages in a directory outside the Godot project and set
`NODE_PATH` to that directory’s `node_modules`. Set
`PLAYWRIGHT_CHROMIUM_EXECUTABLE` to the Chrome or Chromium executable used
for the print.

Run the [HTML exporter](export-reader.cjs) and [PDF printer](print-reader.cjs)
from the repository root. Use a fresh output folder for each release.

```sh
node games/robos-rts/book/export-reader.cjs ../starfall-book-0.1.0 0.1.0
node games/robos-rts/book/print-reader.cjs ../starfall-book-0.1.0
```

The HTML reader, images, sample audio, and PDF are published together at
[rowbose.com/books/starfall-command/0.1.0/](https://rowbose.com/books/starfall-command/0.1.0/).
