Feature: Ordering
  An order holds the pet, and every step of the order keeps the pet in step.

  Background:
    Given I have called "orders.place"
      | petId    | biscuit         |
      | customer | Ada             |
      | email    | ada@example.com |
    And I remember the result "id" as "order"

  Scenario: Placing an order reserves the pet at today's price
    Then the result "status" is "placed"
    And the result "total" is "45000"
    When I call "pets.get"
      | id | biscuit |
    Then the result "status" is "reserved"

  Scenario: Two people cannot order the same pet
    When I call "orders.place"
      | petId    | biscuit         |
      | customer | Grace           |
      | email    | grace@example.com |
    Then it fails with "pet-not-available"

  Scenario: A refused order leaves nothing behind
    When I call "orders.place"
      | petId    | juniper      |
      | customer | Grace        |
      | email    | not an email |
    Then it fails with "invalid"
    When I call "pets.get"
      | id | juniper |
    Then the result "status" is "available"

  Scenario: Delivery sells the pet
    Given I have called "orders.approve"
      | id | {order} |
    When I call "orders.deliver"
      | id | {order} |
    Then the result "status" is "delivered"
    When I call "pets.get"
      | id | biscuit |
    Then the result "status" is "sold"

  Scenario: An order must be approved before delivery
    When I call "orders.deliver"
      | id | {order} |
    Then it fails with "wrong-state"

  Scenario: Cancelling frees the pet
    Given I have called "orders.cancel"
      | id | {order} |
    When I call "pets.get"
      | id | biscuit |
    Then the result "status" is "available"

  Scenario: A reserved pet stays listed
    When I call "pets.remove"
      | id | biscuit |
    Then it fails with "not-available"
