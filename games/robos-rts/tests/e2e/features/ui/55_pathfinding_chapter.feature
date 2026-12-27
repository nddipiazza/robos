@pathfinding_chapter
Feature: Pathfinding chapter demonstrations

  Scenario: A Pioneer detours around a Provision Silo
    Given an RTS test scenario
      """
      {"name":"Pathfinding: detour around a building","seed":42,"paused":true,"decor":false,
       "map":{"width":64,"height":40},
       "units":[{"id":"pioneer","type":"pioneer","owner":1,"x":12,"y":16},
                {"id":"silo","type":"silo","owner":1,"x":30,"y":16}]}
      """
    And the pathfinding fixture keeps the cursor away from the window edge
    When the commander clicks unit "pioneer"
    And the commander frames (31, 18) at zoom height 37
    And the commander right-clicks terrain at (50, 16)
    Then "pioneer" has orders "move"
    When the commander saves pathfinding checkpoint "detour-order"
    And the simulation advances 165 ticks
    Then "pioneer" passes alongside "silo" with at least 2.65 units of lateral clearance
    And "pioneer" has orders "move"
    When the commander saves pathfinding checkpoint "detour-corner"
    And the simulation advances 250 ticks
    Then unit "pioneer" is within 1.6 units of (50.0, 16.0)
    And "pioneer" has orders "none"
    When the commander saves pathfinding checkpoint "detour-arrival"

  Scenario: A Rifleman keeps both moves while a Silo closes its crossing
    Given an RTS test scenario
      """
      {"name":"Pathfinding: wait for a Silo gate","seed":42,"paused":true,"decor":false,
       "map":{"width":104,"height":72,"obstacles":[
         {"x":48,"y":0,"w":4,"h":22},{"x":48,"y":26,"w":4,"h":46}]},
       "units":[{"id":"gate","type":"silo_retracted","owner":1,"x":50,"y":24},
                {"id":"scout","type":"rifleman","owner":1,"x":25,"y":24}]}
      """
    And the pathfinding fixture keeps the cursor away from the window edge
    When the commander clicks unit "scout"
    And the commander frames (50, 26) at zoom height 65
    And the commander right-clicks terrain at (76, 24)
    And the commander Shift-right-clicks terrain at (85, 36)
    And the simulation advances 75 ticks
    Then "scout" has orders "move,move"
    And no selected routes are marked
    When the commander frames (49, 24) at zoom height 37
    And the commander saves pathfinding checkpoint "gate-approach"
    And the commander clicks unit "gate"
    And the commander presses "R"
    And the simulation advances 420 ticks
    Then player 1 has 1 surviving "silo" units
    When the commander clicks unit "scout"
    Then only "scout" has "waiting" route feedback west of 48
    And "scout" has orders "move,move"
    When the commander frames (49, 24) at zoom height 37
    And the commander saves pathfinding checkpoint "gate-waiting"
    And the commander clicks unit "gate"
    And the commander presses "R"
    And the simulation advances 48 ticks
    Then player 1 has 1 surviving "silo_retracted" units
    When the commander clicks unit "scout"
    Then no selected routes are marked
    And "scout" has orders "move,move"
    When the simulation advances 110 ticks
    Then unit "scout" is within 2.0 units of (58.0, 24.0)
    And "scout" has orders "move,move"
    When the commander frames (49, 24) at zoom height 37
    And the commander saves pathfinding checkpoint "gate-crossing"
    And the simulation advances 492 ticks
    Then unit "scout" is within 2.0 units of (85.0, 36.0)
    And "scout" has orders "none"
