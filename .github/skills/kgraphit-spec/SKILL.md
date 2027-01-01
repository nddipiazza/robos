---
name: kgraphit-spec
description: Write the promises of a kgraphit app as scenarios in .kgraph/specs/*.feature, using the fixed step vocabulary that kgbuild runs in a sandbox. Use it before changing behavior.
---

# Write a promise

## Input

`$ARGUMENTS`: what must be true, in the words of the person who needs it.

## Procedure

1. Pick the feature it belongs to in `.kgraph/specs/`, or start a new file with `Feature: <name>`.
2. Write one scenario per promise. The title is the promise; the steps are the proof.
3. Run `kgbuild test //specs:<file name>` and see it fail for the right reason before you change anything else. If the promise needs an input or operation that does not exist yet, the build refuses it and names what is missing. That is the right reason too.

```gherkin
  Scenario: Two people cannot order the same pet
    Given I have called "orders.place"
      | petId    | biscuit         |
      | customer | Ada             |
      | email    | ada@example.com |
    When I call "orders.place"
      | petId    | biscuit           |
      | customer | Grace             |
      | email    | grace@example.com |
    Then it fails with "pet-not-available"
```

## Steps

These are the only steps. Anything else does not build.

| Step | Use |
|---|---|
| `I have called "orders.place"` | Setup. It must succeed. A table gives the input |
| `I call "orders.place"` | The action. It may fail |
| `it succeeds` | |
| `it fails with "not-found"` | An error the interface declares, or `invalid` for bad input |
| `the result "status" is "placed"` | One field, always in quotes. Money is in cents: `the result "price" is "45000"` |
| `the result "breed" is empty` | |
| `the result has 3 items` | For lists |
| `the result includes an item whose "name" is "Biscuit"` | |
| `the result has no item whose "name" is "Biscuit"` | |
| `I remember the result "id" as "order"` | Then write `{order}` in later steps |
| `I open "/orders/{order}"` | A screen. `I am on` means the same |
| `I press "Approve"` | A button or link, by its label |
| `I confirm` | Answer yes to a question |
| `I fill in "Email" with "ada@example.com"` | |
| `I choose "Cat" from "Species"` | |
| `I see "Waiting for approval"` | Text a person can read |
| `I do not see "Approve"` | Part of a word counts: a page that says Reserved also shows "Reserve" |
| `I land on "/orders/new-1"` | Made ids are `new-1`, `new-2` and so on |

- `# source: ...` directly above a scenario names the ticket or document that asked for it. Use only one you were given.
- Every scenario starts from the data in `domain/seed.jsonld`. Use its ids.
- A nested input is a dotted name in the table: `| draft.name | Waffles |`. A list has commas.

## Validation

- Each error in the interface has a scenario that causes it.
- Change the behavior back in your head: would the scenario fail? If not, it proves nothing.
