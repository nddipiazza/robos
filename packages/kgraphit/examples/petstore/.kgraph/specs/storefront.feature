Feature: Storefront
  What a person can do in the browser.

  Scenario: Narrow the list down
    Given I open "/"
    When I choose "Cat" from "Species"
    Then I see "Clementine"
    And I do not see "Biscuit"
    When I fill in "Search" with "shy"
    Then I see "Noël"
    And I do not see "Clementine"

  Scenario: Nothing matches
    Given I open "/"
    When I fill in "Search" with "dragon"
    Then I see "No pets match"
    When I press "Show all pets"
    Then I see "Biscuit"

  Scenario: Reserve a pet and take it home
    Given I open "/"
    When I press "Meet Biscuit"
    Then I see "$450.00"
    When I fill in "Your name" with "Ada"
    And I fill in "Email" with "ada@example.com"
    And I press "Reserve"
    Then I land on "/orders/new-1"
    And I see "Waiting for approval"
    When I press "Approve"
    Then I see "Ready for pickup"
    When I press "Hand over Biscuit"
    Then I see "Picked up"
    When I press "See Biscuit"
    Then I see "already has a new family"

  Scenario: The form says what is wrong
    Given I open "/pets/juniper"
    When I fill in "Email" with "nope"
    And I press "Reserve"
    Then I see "Your name is required"
    When I fill in "Your name" with "Ada"
    And I press "Reserve"
    Then I see "Email must be an email address"

  Scenario: Cancelling asks first
    Given I have called "orders.place"
      | petId    | olive           |
      | customer | Ada             |
      | email    | ada@example.com |
    And I remember the result "id" as "order"
    When I open "/orders/{order}"
    And I press "Cancel order"
    Then I see "Olive goes back on the list"
    When I confirm
    Then I see "Cancelled"

  Scenario: List a new pet
    Given I open "/shop"
    When I press "Add a pet"
    And I fill in "Name" with "Waffles"
    And I choose "Dog" from "Species"
    And I fill in "About" with "A very round corgi."
    And I fill in "Traits" with "friendly, short"
    And I fill in "Price" with "600"
    And I press "Add pet"
    Then I see "Waffles"
    And I see "$600.00"

  Scenario: Remove a pet
    Given I open "/shop/marlow"
    When I press "Remove Marlow"
    And I confirm
    Then I land on "/shop"
    And I do not see "Marlow"

  Scenario: An address that leads nowhere
    When I open "/pets/nobody"
    Then I see "That pet is no longer listed"
