@production_attachments
Feature: A Muster Hall builds a Fabrication Module on its adjacent pad
  Scenario: Use the normal command card to build, cancel and replace an attachment
    Given an RTS test scenario
      """
      {"name":"Muster Hall attachment","paused":true,"decor":false,
       "map":{"width":96,"height":64},"players":{"1":{"crystal":200,"aether":100}},
       "units":[{"id":"hall","type":"muster_hall","owner":1,"x":30.5,"y":30}]}
      """
    When the commander clicks unit "hall"
    And the commander presses "C"
    Then player 1 has 150 crystal, 75 aether and 0 supply used
    When the commander selects the building at (36, 30)
    Then the active subgroup is "fabrication_module"
    When the commander frames (33, 30) at zoom height 37
    Then the battlefield is captured as "attachment-selected"
    When the commander presses "Escape"
    Then the battlefield is captured as "attachment-after-cancel"
    And no building stands at (36, 30)
    And player 1 has 187 crystal, 93 aether and 0 supply used
    When the commander clicks unit "hall"
    And the commander presses "C"
    And the commander presses "C"
    And the simulation advances 3200 ticks
    Then a finished "fabrication_module" stands at (36, 30)
    And player 1 has 137 crystal, 68 aether and 0 supply used
    When the commander frames (33, 30) at zoom height 37
    Then the battlefield is captured as "production-attachment"

  Scenario: The occupied pad leaves the command blocked and resources untouched
    Given an RTS test scenario
      """
      {"name":"Blocked attachment pad","paused":true,"decor":false,
       "map":{"width":96,"height":64},"players":{"1":{"crystal":200,"aether":100}},
       "units":[{"id":"hall","type":"muster_hall","owner":1,"x":30.5,"y":30},
                {"type":"silo","owner":1,"x":36,"y":30}]}
      """
    When the commander clicks unit "hall"
    And the commander presses "C"
    Then no "fabrication_module" exists
    And player 1 has 200 crystal, 100 aether and 0 supply used

  Scenario: Train two light units in separate rows and cancel jobs from the production panel
    Given an RTS test scenario
      """
      {"name":"Dual production","paused":true,"decor":false,
       "map":{"width":96,"height":64},"players":{"1":{"crystal":300,"aether":100}},
       "units":[{"type":"colony_hub","owner":1,"x":16,"y":18},
                {"id":"hall","type":"muster_hall","owner":1,"x":30.5,"y":30}]}
      """
    When the commander clicks unit "hall"
    And the commander presses "C"
    And the commander presses "A"
    Then player 1 has 250 crystal, 75 aether and 0 supply used
    When the simulation advances 3200 ticks
    And the commander presses "A"
    And the commander presses "A"
    And the commander presses "A"
    And the simulation advances 320 ticks
    Then "hall" runs 2 paid production lines
    And "hall" has 3 units in production
    And player 1 has 100 crystal, 75 aether and 2 supply used
    And the battlefield is captured as "dual-production"
    When the commander cancels the first waiting reactor job
    Then "hall" runs 2 paid production lines
    And "hall" has 2 units in production
    And player 1 has 150 crystal, 75 aether and 2 supply used
    When the commander cancels reactor lane 2
    Then "hall" runs 1 paid production line
    And player 1 has 200 crystal, 75 aether and 1 supply used

  Scenario: Research Efficient Surge on the same pad instead of dual production
    Given an RTS test scenario
      """
      {"name":"Infantry research module","paused":true,"decor":false,
       "map":{"width":96,"height":64},"players":{"1":{"crystal":400,"aether":250}},
       "units":[{"type":"colony_hub","owner":1,"x":16,"y":18},
                {"id":"hall","type":"muster_hall","owner":1,"x":30.5,"y":30},
                {"id":"rifle","type":"rifleman","owner":1,"x":44,"y":34,"hp":8}]}
      """
    When the commander clicks unit "rifle"
    And the commander presses "T"
    Then "rifle" has 8 HP and 0 seconds of Surge
    When the commander clicks unit "hall"
    And the commander presses "T"
    Then player 1 has 400 crystal, 250 aether and 1 supply used
    When the commander presses "X"
    And the commander presses "C"
    And the simulation advances 1600 ticks
    Then a finished "research_module" stands at (36, 30)
    And no "fabrication_module" exists
    When the commander presses "T"
    And the simulation advances 64 ticks
    Then "hall" runs 1 paid production line
    And player 1 has 250 crystal, 100 aether and 1 supply used
    And the battlefield is captured as "infantry-research"
    When the simulation advances 700 ticks
    And the commander clicks unit "rifle"
    And the commander presses "T"
    Then "rifle" has 3 HP and 11 seconds of Surge

  Scenario: Lift, reject an obstructed landing and reconnect the module from the battlefield
    Given an RTS test scenario
      """
      {"name":"Relocatable production","paused":true,"decor":false,
       "map":{"width":112,"height":72},"players":{"1":{"crystal":400,"aether":100}},
       "units":[{"type":"colony_hub","owner":1,"x":15,"y":18},
                {"id":"hall","type":"muster_hall","owner":1,"x":30.5,"y":30},
                {"id":"landing_blocker","type":"silo","owner":1,"x":51,"y":30}]}
      """
    When the commander frames (46, 32) at zoom height 58
    And the commander clicks unit "hall"
    And the commander presses "C"
    And the simulation advances 3200 ticks
    And the commander presses "A"
    And the simulation advances 64 ticks
    And the commander presses "L"
    And the simulation advances 64 ticks
    Then "hall" is airborne with 1 reserved job
    When the commander right-clicks terrain at (43, 36)
    And the simulation advances 320 ticks
    Then unit "hall" is within 2.0 units of (43.0, 36.0)
    And "hall" is airborne with 1 reserved job
    When the commander clicks unit "landing_blocker"
    And the commander clicks the airborne unit "hall"
    Then the commander has selected "hall"
    And the battlefield is captured as "airborne-production"
    When the commander presses "L"
    And the commander clicks a targeted point at (51, 30)
    Then the command card is targeting "land"
    And "hall" is airborne with 1 reserved job
    When the commander presses "C"
    And the commander clicks a targeted point at (31, 30)
    And the simulation advances 404 ticks
    Then unit "hall" is within 0.1 units of (30.5, 30.0)
    And "hall" is grounded with a "fabrication_module" attached
    When the simulation advances 1600 ticks
    Then player 1 has 1 surviving "rifleman" units
    And player 1 has 300 crystal, 75 aether and 1 supply used

  Scenario: Land a flying Muster Hall and build either attachment from the command card
    Given an RTS test scenario
      """
      {"name":"Landing with an attachment","paused":true,"decor":false,
       "map":{"width":112,"height":72},"players":{"1":{"crystal":400,"aether":100}},
       "units":[{"type":"colony_hub","owner":1,"x":15,"y":18},
                {"id":"hall","type":"muster_hall","owner":1,"x":30,"y":30},
                {"id":"pad_blocker","type":"silo","owner":1,"x":42.3,"y":24}]}
      """
    When the commander frames (40, 31) at zoom height 58
    And the commander clicks unit "hall"
    And the commander presses "L"
    And the simulation advances 64 ticks
    And the commander presses "X"
    Then the command card is targeting "land_research_module"
    And the landing preview at (36, 24) is captured as "landing-blocked-pad"
    When the commander clicks a targeted point at (36, 24)
    Then the command card is targeting "land_research_module"
    And "hall" is airborne with 0 reserved jobs
    And the landing preview at (36, 36) is captured as "landing-research-module"
    When the commander presses "L"
    Then the command card is targeting "land"
    And the landing preview at (36, 36) is captured as "landing-hall-only"
    When the commander presses "X"
    And the commander clicks a targeted point at (36, 36)
    And the simulation advances 600 ticks
    Then "hall" is grounded with a "research_module" attached
    And player 1 has 350 crystal, 50 aether and 0 supply used
    When the simulation advances 1600 ticks
    And the commander presses "L"
    And the simulation advances 64 ticks
    And the commander presses "C"
    Then the command card is targeting "land_fabrication_module"
    And the landing preview at (44, 31) is captured as "landing-fabrication-module"
    When the commander clicks a targeted point at (44, 31)
    And the simulation advances 600 ticks
    Then "hall" is grounded with a "fabrication_module" attached
    And player 1 has 300 crystal, 25 aether and 0 supply used
