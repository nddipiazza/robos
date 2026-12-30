---
name: kgraphit-entity
description: Create or change data in a kgraphit contract, meaning an Entity and its fields, an Enum, a lifecycle (StateMachine) or starting data (Seed) in .kgraph/domain/.
---

# Describe data

## Input

`$ARGUMENTS`: the thing to describe, or the field to add.

## Shapes

All of these go in the `@graph` list of a file in `.kgraph/domain/`.

```json
{ "@id": "petstore:Size", "@type": "Enum", "values": ["small", "medium", "large"] }
```

```json
{
  "@id": "petstore:Pet",
  "@type": "Entity",
  "label": "Pet",
  "fields": [
    { "name": "id", "type": "id" },
    { "name": "name", "label": "Name", "type": "string", "maxLength": 40 },
    { "name": "size", "label": "Size", "type": "petstore:Size", "optional": true }
  ],
  "invariants": [{ "id": "has-name", "that": "self.name != ''", "message": "A pet needs a name" }]
}
```

```json
{
  "@id": "petstore:PetLifecycle",
  "@type": "StateMachine",
  "entity": "petstore:Pet",
  "field": "status",
  "initial": "available",
  "transitions": [{ "name": "reserve", "from": ["available"], "to": "reserved" }]
}
```

- Field types: `id`, `string`, `text` (long), `email`, `datetime`, `int`, `money` (whole cents), `float`, `bool`, `list<string>`, or the `@id` of an Enum.
- Field keys: `name`, `type`, `label`, `hint`, `optional`, `default`, `ref` (the `@id` of another Entity), `minLength`, `maxLength`, `min`, `max`.
- The first field is always `id`. Field names are camelCase, enum values are lowercase words.

## What else a change needs

- **A required field**: give it a `default`, or set it in every `create` step, and add it to every row in `domain/seed.jsonld`. An `optional` field needs none of this.
- **A field people fill in**: give it a `label` and add it to the WIT record the form uses (`option<...>` when optional). The form then has it.
- **A new Enum or enum value**: add its words to the `Copy` clause in `ui/`, under `enums`.
- **A new Entity**: exactly one Module in `wiring/` lists it in `owns`, and that module's Policy grants `store.read <@id>`, `store.write <@id>` and `random.id`.
- **A new status**: some transition must reach it.

## Validation

- `kgraphit check`, then `kgbuild test`.
