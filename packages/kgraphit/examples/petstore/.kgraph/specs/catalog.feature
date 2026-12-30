Feature: Catalog
  The shop lists its pets and keeps the listing honest.

  Scenario: Find pets by species
    When I call "pets.find"
      | species | cat |
    Then the result has 2 items

  Scenario Outline: Search is forgiving
    When I call "pets.find"
      | text | <text> |
    Then the result includes an item whose "name" is "<name>"

    Examples:
      | text        | name       |
      | BEAGLE      | Biscuit    |
      | noel        | Noël       |
      | shy cat     | Noël       |
      | sun noon    | Clementine |

  Scenario: Add a pet
    When I call "pets.add"
      | draft.name    | Waffles               |
      | draft.species | dog                   |
      | draft.about   | A very round corgi.   |
      | draft.tags    | friendly, short       |
      | draft.price   | 60000                 |
    Then the result "status" is "available"
    And the result "breed" is empty

  Scenario: A pet needs a sensible price
    When I call "pets.add"
      | draft.name    | Waffles             |
      | draft.species | dog                 |
      | draft.about   | A very round corgi. |
      | draft.tags    | friendly            |
      | draft.price   | 5                   |
    Then it fails with "invalid"

  Scenario: Edit a pet
    When I call "pets.update"
      | id            | biscuit           |
      | draft.name    | Biscuit           |
      | draft.species | dog               |
      | draft.about   | Knows three tricks now. |
      | draft.tags    | clever            |
      | draft.price   | 47500             |
    Then the result "price" is "47500"
    And the result "status" is "available"

  Scenario: Remove a pet
    Given I have called "pets.remove"
      | id | marlow |
    Then it succeeds
    When I call "pets.get"
      | id | marlow |
    Then it fails with "not-found"

  Scenario: Count the stock
    When I call "pets.inventory"
    Then the result "available" is "7"
    And the result "sold" is "0"
