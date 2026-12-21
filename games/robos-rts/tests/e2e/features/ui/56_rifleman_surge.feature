@rifleman_surge
Feature: The Rifleman's Surge Injector trades health for a temporary speed boost
  Scenario: One Rifleman activates Surge and outruns an unboosted Rifleman
    Given the game view is ready for control group input
    And an RTS test scenario
      """
      {
        "name": "Surge Injector - movement",
        "seed": 42, "paused": true, "decor": false,
        "map": {"width": 88, "height": 56},
        "units": [
          {"id": "control", "type": "rifleman", "owner": 1, "x": 24, "y": 23},
          {"id": "surge", "type": "rifleman", "owner": 1, "x": 24, "y": 33}
        ]
      }
      """
    When the commander clicks unit "surge"
    And the commander frames (40, 28) at zoom height 38
    Then "surge" has 45 HP and 0 seconds of Surge
    And the Surge checkpoint "ready" is captured
    When the commander presses "T"
    Then "surge" has 35 HP and 11 seconds of Surge
    And "control" has 45 HP and 0 seconds of Surge
    And the Surge checkpoint "activated" is captured
    When the commander clicks unit "control"
    And the commander frames (40, 28) at zoom height 38
    And the commander right-clicks terrain at (65, 23)
    And the commander clicks unit "surge"
    And the commander frames (40, 28) at zoom height 38
    And the commander right-clicks terrain at (65, 33)
    And the simulation advances 192 ticks
    Then "surge" has 35 HP and 8 seconds of Surge
    And "surge" has traveled 1.50 times as far east as "control" from x 24
    And the Surge checkpoint "moving" is captured
    When the simulation advances 511 ticks
    Then "surge" has 0.02 seconds of Surge remaining
    When the simulation advances 1 ticks
    Then "surge" has 35 HP and 0 seconds of Surge
    And the Surge checkpoint "expired" is captured

  Scenario: A Rifleman with Surge fires more often at a stationary target
    Given the game view is ready for control group input
    And an RTS test scenario
      """
      {
        "name": "Surge Injector - firing",
        "seed": 42, "paused": true, "decor": false,
        "map": {"width": 72, "height": 56},
        "units": [
          {"id": "control", "type": "rifleman", "owner": 1, "x": 31, "y": 23},
          {"id": "surge", "type": "rifleman", "owner": 1, "x": 31, "y": 33},
          {"id": "control_silo", "type": "silo", "owner": 2, "x": 36, "y": 23},
          {"id": "surge_silo", "type": "silo", "owner": 2, "x": 36, "y": 33}
        ]
      }
      """
    When the commander clicks unit "surge"
    And the commander presses "T"
    Then "surge" has 35 HP and 11 seconds of Surge
    When the commander frames (35, 28) at zoom height 34
    And the simulation advances 192 ticks
    Then "surge" fires at "surge_silo" with shorter shot intervals than "control" at "control_silo"
    And the Surge checkpoint "firing" is captured

  Scenario: A squad using Surge defeats an equally sized unboosted squad
    Given the game view is ready for control group input
    And an RTS test scenario
      """
      {
        "name": "Surge Injector - squad fight",
        "seed": 42, "paused": true, "decor": false,
        "map": {"width": 72, "height": 56},
        "units": [
          {"id": "blue_1", "type": "rifleman", "owner": 1, "x": 30, "y": 22},
          {"id": "blue_2", "type": "rifleman", "owner": 1, "x": 30, "y": 26},
          {"id": "blue_3", "type": "rifleman", "owner": 1, "x": 30, "y": 30},
          {"id": "blue_4", "type": "rifleman", "owner": 1, "x": 30, "y": 34},
          {"id": "red_1", "type": "rifleman", "owner": 2, "x": 40, "y": 22},
          {"id": "red_2", "type": "rifleman", "owner": 2, "x": 40, "y": 26},
          {"id": "red_3", "type": "rifleman", "owner": 2, "x": 40, "y": 30},
          {"id": "red_4", "type": "rifleman", "owner": 2, "x": 40, "y": 34}
        ]
      }
      """
    When the commander frames (35, 28) at zoom height 32
    And the commander presses "F2"
    Then the commander has selected "blue_1,blue_2,blue_3,blue_4"
    And player 1 has 4 surviving "rifleman" units
    And player 2 has 4 surviving "rifleman" units
    When the commander presses "T"
    Then "blue_1" has 35 HP and 11 seconds of Surge
    And "blue_2" has 35 HP and 11 seconds of Surge
    And "blue_3" has 35 HP and 11 seconds of Surge
    And "blue_4" has 35 HP and 11 seconds of Surge
    And "red_1" has 45 HP and 0 seconds of Surge
    And "red_2" has 45 HP and 0 seconds of Surge
    And "red_3" has 45 HP and 0 seconds of Surge
    And "red_4" has 45 HP and 0 seconds of Surge
    And the Surge checkpoint "squad-ready" is captured
    When the simulation advances 95 ticks
    Then the Surge checkpoint "squad-exchange" is captured
    When the simulation advances 161 ticks
    Then player 1 has at least 1 surviving "rifleman" units
    And player 2 has 0 surviving "rifleman" units
    And the Surge checkpoint "squad-result" is captured
