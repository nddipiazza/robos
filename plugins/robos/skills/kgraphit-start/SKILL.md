---
name: kgraphit-start
description: Start a new kgraphit app from an empty folder. It gives the files every contract needs, a small example that builds, and the order to write a whole app in.
---

# Start a kgraphit app

An app is a folder named `.kgraph/` that says what the app is. `kgbuild` derives the program from it. You write no source code.

## Input

`$ARGUMENTS`: what the app is for, who uses it, and what it must never get wrong.

## Procedure

1. Choose a short lowercase name, such as `shed`. It starts the `@id` of every clause.
2. Write the files below with your own data, one operation and one screen. Run `kgbuild lock`, then `kgbuild test`, and fix what it says until `specs passed`.
3. Add the rest one operation at a time: its promise (`kgraphit-spec`), its data (`kgraphit-entity`), its steps (`kgraphit-operation`), its screen (`kgraphit-screen`). Run `kgbuild test` after each. Do not write the whole app before the first build.
4. Compare the request with `specs/`, line by line. Every sentence that promises something has a scenario.

## The files

This is a complete app, except for the steps, the screen and the scenario. Those shapes are in the other skills.

`.kgraph/package.jsonld`

```json
{
  "@context": "context.jsonld",
  "@id": "shed:package",
  "@type": "Package",
  "name": "shed",
  "title": "Tool Shed",
  "description": "Neighbors borrow tools from a shared shed.",
  "version": "1.0.0"
}
```

`.kgraph/context.jsonld`

```json
{
  "@context": { "@vocab": "https://robos.dev/ns/kgraphit#", "commons": "urn:kgraph:commons:", "shed": "urn:kgraph:shed:" },
  "@id": "shed:context"
}
```

Every other `.jsonld` file is a list of clauses. In `ui/screens/` the context is `../../context.jsonld`.

`.kgraph/domain/tools.jsonld`, with the starting data at the end

```json
{
  "@context": "../context.jsonld",
  "@graph": [
    { "@id": "shed:ToolStatus", "@type": "Enum", "values": ["ready", "lent"] },
    {
      "@id": "shed:Tool",
      "@type": "Entity",
      "label": "Tool",
      "fields": [
        { "name": "id", "type": "id" },
        { "name": "name", "label": "Name", "type": "string", "maxLength": 40 },
        { "name": "status", "type": "shed:ToolStatus", "default": "ready" }
      ]
    },
    {
      "@id": "shed:ToolLifecycle",
      "@type": "StateMachine",
      "entity": "shed:Tool",
      "field": "status",
      "initial": "ready",
      "transitions": [{ "name": "lend", "from": ["ready"], "to": "lent" }]
    },
    {
      "@id": "shed:seed/tools",
      "@type": "Seed",
      "entity": "shed:Tool",
      "rows": [{ "id": "ladder", "name": "Ladder", "status": "ready" }]
    }
  ]
}
```

`.kgraph/contracts/tools.wit`, one file for each module

```wit
package shed:tools@1.0.0;

/// The tools in the shed
interface tools {
  use domain.{tool};

  enum lend-error { not-found, wrong-state }

  /// Every tool, by name
  find: func() -> list<tool>;

  /// Lend a tool to a neighbor
  lend: func(id: string) -> result<tool, lend-error>;
}
```

`.kgraph/contracts/http.jsonld`

```json
{
  "@context": "../context.jsonld",
  "@graph": [
    { "@id": "shed:http/tools-find", "@type": "HttpBinding", "operation": "tools.find", "method": "GET", "path": "/api/tools" },
    { "@id": "shed:http/tools-lend", "@type": "HttpBinding", "operation": "tools.lend", "method": "POST", "path": "/api/tools/{id}/lend", "status": 200 },
    { "@id": "shed:http/errors", "@type": "HttpErrors", "status": { "not-found": 404, "wrong-state": 409 } }
  ]
}
```

`.kgraph/policy/effects.jsonld`

```json
{
  "@context": "../context.jsonld",
  "@graph": [
    { "@id": "shed:policy/tools", "@type": "Policy", "module": "shed:module/tools", "allow": ["store.read shed:Tool", "store.write shed:Tool"] }
  ]
}
```

`.kgraph/wiring/assembly.jsonld`

```json
{
  "@context": "../context.jsonld",
  "@graph": [
    { "@id": "shed:module/tools", "@type": "Module", "implements": "tools", "owns": ["shed:Tool"], "uses": [] },
    { "@id": "shed:app", "@type": "App", "currency": "USD", "modules": ["shed:module/tools"], "web": "shed:web" }
  ]
}
```

A module that calls another module's operations lists it in `uses`.

`.kgraph/ui/app.jsonld`

```json
{
  "@context": "../context.jsonld",
  "@graph": [
    {
      "@id": "shed:web",
      "@type": "WebApp",
      "title": "Tool Shed",
      "tagline": "Borrow it, use it, bring it back.",
      "home": "/",
      "language": "en",
      "nav": [{ "label": "Tools", "to": "/" }]
    },
    {
      "@id": "shed:theme",
      "@type": "Theme",
      "light": {
        "page": "#f6f4ee", "surface": "#fffdf8", "ink": "#22262b", "muted": "#555b63", "line": "#d6d2c6",
        "accent": "#8a3b12", "onAccent": "#ffffff", "good": "#1d6b3a", "warn": "#855000", "bad": "#a52a2a"
      },
      "dark": {
        "page": "#16181b", "surface": "#1f2226", "ink": "#eceae4", "muted": "#aeb2b8", "line": "#3a3f46",
        "accent": "#f0a070", "onAccent": "#2a1206", "good": "#7fd49b", "warn": "#efb860", "bad": "#ff9d94"
      },
      "fonts": { "display": "Georgia, serif", "body": "system-ui, sans-serif" },
      "radius": 8,
      "tones": { "ToolStatus": { "ready": "good", "lent": "warn" } }
    },
    {
      "@id": "shed:copy",
      "@type": "Copy",
      "enums": { "ToolStatus": { "ready": "In the shed", "lent": "Lent out" } },
      "errors": { "tools": { "not-found": "That tool is no longer listed.", "wrong-state": "Somebody borrowed it just before you." } }
    }
  ]
}
```

Choose colors that suit the app. Text that is too faint to read is an error. A tone is `good`, `warn`, `bad` or `plain`.

## Rules

- `kgraph.lock` is written by `kgbuild lock`. Never write it yourself.
- Names such as `ToolStatus` in `tones` and `enums` are the `@id` without `shed:`.
- Nothing under `.kgraph/` is source code: no `.js`, `.html` or `.css`.

## Done when

- `kgbuild test` ends with `specs passed`, and every promise in the request has a scenario.
- `kgbuild run` shows the app in a browser.
