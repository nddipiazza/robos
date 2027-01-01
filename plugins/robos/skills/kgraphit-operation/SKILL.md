---
name: kgraphit-operation
description: Create or change what a kgraphit app can be asked to do, meaning a function in a WIT interface, its Operation steps, its policy grants and its HTTP address.
---

# Describe behavior

One operation is four clauses that must agree. Write them in this order.

## Input

`$ARGUMENTS`: the question or action, who asks it, and how it can fail.

## Procedure

1. **The promise**, in `.kgraph/contracts/<interface>.wit`. Names are kebab-case here and camelCase everywhere else.

   ```wit
   enum state-error { not-found, wrong-state }

   /// Put an order on hold
   pause: func(id: string) -> result<order, state-error>;
   ```

   Types: `string`, `bool`, `u32`, `f64`, `option<T>`, `list<T>`, a `record`, or a domain type listed in `use domain.{...}`. A function that cannot fail returns `T`. One that returns nothing but can fail returns `result<_, my-error>`.

2. **The steps**, in `.kgraph/behavior/`.

   ```json
   {
     "@id": "petstore:orders/pause",
     "@type": "Operation",
     "implements": "orders.pause",
     "steps": [
       { "id": "load", "load": "petstore:Order", "by": "input.id", "as": "order", "else": "not-found" },
       { "id": "pause", "transition": "order", "via": "pause", "else": "wrong-state" },
       { "id": "done", "return": "order" }
     ]
   }
   ```

   | Step | Keys | Meaning |
   |---|---|---|
   | `find` | `where`, `orderBy`, `as` | A list. `it` is each one. `"orderBy": ["-placedAt"]` is newest first |
   | `load` | `by`, `as`, `else` | One by id, or fail |
   | `require` | `else` | Fail unless the expression is true |
   | `call` | `with`, `as`, `else` | Another module's operation. `else` maps each of its errors to one of yours |
   | `create` | `from`, `set`, `as` | `from` copies the matching fields of a record |
   | `update` | `from`, `set` | Changes an entity loaded earlier, by its `as` name |
   | `transition` | `via`, `set`, `else` | The only way to change a lifecycle field |
   | `delete` | | Removes an entity loaded earlier |
   | `return` | | The last step. An expression, or an object of expressions. Leave it out when the function returns nothing (`result<_, ...>`) |

3. **The grants**, in `.kgraph/policy/`: `store.read <entity>`, `store.write <entity>`, `clock.now`, `random.id` (needed by `create`). Grant only what a step uses.

4. **The address**, in `.kgraph/contracts/http.jsonld`, unless only other modules call it.

   ```json
   { "@id": "petstore:http/orders-pause", "@type": "HttpBinding", "operation": "orders.pause", "method": "POST", "path": "/api/orders/{id}/pause", "status": 200 }
   ```

   `GET` may not change anything. A record that fills the whole request needs `"body": "<parameter>"`. Each error needs a 4xx status in the `HttpErrors` clause.

## Expressions

- `input.<parameter>`, the `as` names of earlier steps, `clock.now()`.
- `== != < <= > >= && || ! + - * / % ? : in`, `pets.size()`, `it.name.contains('x')`, `startsWith`, `endsWith`.
- On any list: `pet.tags.exists(t, t == 'calm')`, and in the same way `filter`, `all`, `map` and `sum`.
- Text and enum values are in single quotes: `it.status == 'available'`.
- A value worked out from others goes in the `set` of every `create` and `update` that changes them.
- An optional value must be tested before use: `input.text == null || it.name.contains(input.text)`.
- Anything more (dates, typos, distance) is a tool from the Commons. Use `kgraphit-commons`.

## Validation

- `kgraphit check` reports a missing grant, an unhandled error or a wrong type at the step that has it.
- Every error the interface declares has a scenario that causes it. Use `kgraphit-spec`.
