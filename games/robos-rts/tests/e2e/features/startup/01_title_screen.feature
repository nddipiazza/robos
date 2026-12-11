@title_screen
Feature: Start and resume Starfall Command from its title screen
  Scenario: The menu opens settings and starts a skirmish that can resume
    Given Starfall Command is idle on the title screen
    And the title screen is captured
    When the commander clicks Settings on the title screen
    Then the title shows the "settings" page
    And Alt+Enter and Shift+F11 toggle fullscreen without leaving Settings
    When the commander presses "Escape"
    Then the title shows the "main" page
    When the commander clicks Skirmish on the title screen
    Then the title shows the "skirmish" page
    When the commander chooses Iron Narrows and starts from the title
    Then Iron Narrows is running with finite deposits
    When the commander remembers the match and puts a worker in group 1
    And the commander returns to the title from the battlefield
    Then the match is paused at the title
    When the commander presses "Enter"
    Then the same match and control group resume
    When the commander returns to the title from the battlefield
    Then the title shows the "main" page

  @coop
  Scenario: Co-op mode in the top navigation bar launches The Lantern Vault with an AI partner
    Given the title shows the "main" page
    When the commander clicks Co-op on the title screen
    Then the title shows the "coop" page
    When the commander launches The Lantern Vault from the Co-op lobby
    Then The Lantern Vault is running with an AI partner
    When the commander returns to the title from the battlefield
    Then the title shows the "main" page

  @campaign
  Scenario: The first victory unlocks the White Ridge mission
    Given the title shows the "main" page
    When the commander clicks Campaign on the title screen
    Then the title shows the "campaign" page
    And campaign entry offers "Begin Campaign"
    And opening mission access is [true, false, false]
    When the commander presses "Enter"
    Then campaign staging shows the "cantina"
    When the commander prepares the first available operation
    And the commander confirms replacing a paused battle if prompted
    Then mission 1 begins with its voiced cinematic
    When the commander skips the cinematic and clears the route
    Then Cut the Signal is complete and five survivors have joined
    When the commander opens the replay picker from the campaign result
    Then the restart picker defaults to "normal"
    When the commander presses "Escape"
    Then the campaign result is visible again
    When the commander presses "Shift+Tab"
    And the commander presses "Enter"
    Then campaign staging shows the "cantina"
    When the commander prepares the first available operation
    Then mission 2 begins with its voiced cinematic
    When the commander opens the restart picker from the pause menu
    Then the restart picker defaults to "normal"
    When the commander presses "Escape"
    Then the campaign pause menu is visible again
    When the commander presses "Enter"
    And the commander selects the next difficulty and confirms restart
    Then mission 2 begins with its voiced cinematic
    And the active mission difficulty is "hard"
    When the commander skips the cinematic and waits for the first Directorate raid
    Then the dig site is sending raiders toward the staging base
    When the commander cancels leaving an active campaign
    And the commander leaves the campaign for the title
    And the commander clicks Campaign on the title screen
    Then the title shows the "campaign" page
    And campaign entry offers "Continue Campaign"
    And opening mission access is [true, true, false]
    When the commander cancels replacing the paused mission
    Then the title shows the "campaign" page
    When the commander presses "Escape"
    Then campaign staging shows the "cantina"
    When the commander presses "Escape"
    Then campaign entry offers "Continue Campaign"
    When the commander presses "Escape"
    Then the title shows the "main" page

  @campaign_staging
  Scenario: The bridge offers parallel operations, refits, dialogue and replays
    Given the rescue at Hold for Dawn is complete
    When the commander clicks Campaign on the title screen
    Then campaign entry offers "Continue Campaign"
    When the commander presses "Enter"
    Then campaign staging shows the "bridge"
    And the bridge offers both colony and relic operations
    When the commander visits the hangar and talks to the quartermaster
    Then the quartermaster's reply is visible
    When the commander buys Combat Shields from the Armory
    Then the refit is marked installed
    When the commander commits to Prismatic Lining in the Laboratory
    Then the Lab project is installed
    When the commander opens the Mission Archive and selects Cut the Signal
    Then Cut the Signal is ready to replay
    When the commander presses "Escape"
    And the commander presses "Escape"
    And the commander presses "Escape"
    Then the title shows the "main" page

  @campaign_reset
  Scenario: New Campaign starts over after confirmation
    Given the rescue at Hold for Dawn is complete
    When the commander clicks Campaign on the title screen
    And the commander selects New Campaign from More
    When the commander presses "Escape"
    Then campaign entry offers "Continue Campaign"
    And opening mission access is [true, true, true]
    When the commander selects New Campaign from More
    And the commander confirms starting a new campaign
    Then campaign staging shows the "cantina"
    And opening mission access is [true, false, false]
    And the campaign reset clears the archive and paused mission
    When the commander prepares the first available operation
    Then mission 1 begins with its voiced cinematic
    When the commander skips the campaign opening and returns to the title
    Then the title shows the "main" page

  Scenario: Practice scenarios and the map editor are available from the title
    When the commander clicks Scenarios on the title screen
    Then the title shows the "scenarios" page
    When the commander presses "Down"
    And the commander presses "Enter"
    And the commander confirms replacing a paused battle if prompted
    Then Colony Macro Economy is open in the battlefield
    When the commander returns to the title from the battlefield
    And the commander clicks Map Editor on the title screen
    Then the map editor is open
