# Export an edition

The manuscript starts at [the table of contents](table-of-contents.md). Edition
0.0.2 adds an introduction to JSON and JSON-LD and a Blender model lab.
The screenshot revision uses the same edition number and adds Blender editor
and Godot interface captures. Its game source and labs are pinned to the
`starfall-command-book-v0.0.2-screenshots` tag.

The HTML exporter uses Node.js 22.12 or later with `marked@16.4.2` and
`mermaid@11.14.0`. PDF printing uses `playwright-core@1.61.1` and Chromium.
Install the packages in a directory outside the Godot project and set
`NODE_PATH` to that directory’s `node_modules`. Set
`PLAYWRIGHT_CHROMIUM_EXECUTABLE` to the Chrome or Chromium executable used
for the print.

Run these commands from the repository root. Use a fresh output folder for
each release.

```sh
node games/robos-rts/book/export-reader.cjs ../starfall-book-0.0.2 0.0.2 starfall-command-book-v0.0.2-screenshots
node games/robos-rts/book/print-reader.cjs ../starfall-book-0.0.2
```

The HTML reader, images, sample audio, and PDF are published together at
[rowbose.com/books/starfall-command/0.0.2/](https://rowbose.com/books/starfall-command/0.0.2/).
