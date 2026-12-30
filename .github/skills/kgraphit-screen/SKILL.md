---
name: kgraphit-screen
description: Create or change what people see in a kgraphit app, meaning a Screen, its data, buttons and forms, the words in the Copy clause and the navigation, all in .kgraph/ui/.
---

# Describe a screen

There is no HTML, CSS or script. A Screen is a tree of components from a fixed list, bound to operations.

## Input

`$ARGUMENTS`: what a person wants to see or do, and where.

## Shape

In a file in `.kgraph/ui/screens/`:

```json
{
  "@id": "petstore:screen/orders",
  "@type": "Screen",
  "title": "Orders",
  "path": "/orders",
  "state": [{ "name": "status", "type": "petstore:OrderStatus" }],
  "data": [{ "name": "orders", "query": "orders.find", "with": { "status": "state.status" } }],
  "view": [
    { "is": "Choice", "label": "Status", "bind": "status" },
    {
      "is": "Each", "each": "orders", "as": "order", "layout": "rows",
      "view": [{ "is": "Card", "label": "Order for {order.petName}", "to": "/orders/{order.id}", "view": [{ "is": "Text", "text": "{order.petName}" }] }],
      "empty": [{ "is": "Text", "text": "No orders yet." }]
    }
  ]
}
```

## Components

| Component | Keys |
|---|---|
| `Stack` `Row` `Split` `Panel` | `view` |
| `Card` | `view`, and `to` with a `label` when it links |
| `Section` | `title`, `view` |
| `Heading` | `text`, `level` 2 or 3 |
| `Text` | `text`, `tone`: normal, muted, strong, lead |
| `Badge` | `value`: an enum value |
| `Art` | `value`: an enum value with a picture in `ui/assets/`, `alt` |
| `Facts` | `items`: `label`, `text`, optional `when` |
| `Stat` | `label`, `text` |
| `Link` | `label`, `to` |
| `Button` | `label`, `do`, `tone`: primary, quiet, danger |
| `Search` | `label`, `bind`: a string state |
| `Choice` | `label`, `bind`: an enum state |
| `Each` | `each`, `as`, `view`, `empty`, `layout`: grid, rows, inline |
| `When` | `when`, `view`, optional `else` |
| `Form` | `run`, `submit`, `do`, optional `with`, `values`, `labels`, `as` |

- `do` is a list of `{ "run": "orders.cancel", "with": {...}, "as": "order", "confirm": "Cancel it?" }`, `{ "go": "/orders/{order.id}" }`, `{ "set": { "status": "null" } }`, `{ "say": "Done." }`.
- A `Form` makes its own inputs from the operation. Give it `with` for what the person should not fill in.
- Text has `{expression}` holes. Keys such as `when`, `with`, `value`, `each` and `set` are expressions, so plain text in them needs single quotes: `"'available'"`.
- State without `initial` starts empty and may be null.

## What else a change needs

- Every operation a screen uses has an HTTP address, and words for each of its errors in the `Copy` clause, under `errors.<module>`.
- A value that may be missing is shown inside a `When` or a fact with `when`.
- A new screen that people start from belongs in `nav` of the `WebApp` clause.

## Validation

- `kgraphit check`, then a scenario that opens the screen (`kgraphit-spec`), then `kgbuild test`.
- `kgbuild run` shows it in a browser.
