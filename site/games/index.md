---
layout: game
title: Games
permalink: /games/
description: "Games built by AI agents inside RobOS, including Starfall Command with three-faction AI skirmishes and a Godot map editor, and RobOS Party Game on your TVs."
bg_video: /assets/games/tabletop-bg.mp4
bg_poster: /assets/games/tabletop-bg-poster.jpg
accent: "#e0b252"
og_image_alt: "RobOS Games — Games built by AI agents in Godot 4"
schema_type: CollectionPage
keywords: "RobOS Games, AI-built games, Godot 4 games, Realm of Heroes CRPG, Tabletop RPG, Starfall Command RTS, Quest Warrior Dragon JRPG, RobOS Party Game, AI party game, autonomous game testing"
---
<section class="g-hero wrap">
  <p class="kicker">Built by agents · Verified on video</p>
  <h1 class="g-title">RobOS Games</h1>
  <p class="lead">Play role-playing and strategy games, or get friends together for party games on your TV and phones.</p>
  <div class="cta">
    <a class="btn" href="#video-games">Video Games</a>
    <a class="btn btn-ghost" href="{{ '/games/quest-warrior-dragon/development-guide/' | relative_url }}">Learn Godot 4</a>
    <a class="btn" href="#party-games">Party Games</a>
    <a class="btn btn-ghost" href="https://github.com/nddipiazza/robos/tree/main/games" target="_blank" rel="noopener">View source</a>
  </div>
  <span class="scroll">Scroll ↓</span>
</section>

<div class="g-sec wrap" id="worlds">
  <section class="game-collection" id="video-games" aria-labelledby="video-games-title">
    <h2 class="h2" id="video-games-title">Video Games</h2>
    <div class="hub three">
      <a href="{{ '/games/crpg/' | relative_url }}" style="background-image:url('{{ '/assets/games/crpg-bg-poster.jpg' | relative_url }}');--accent:#5ec8e5">
        <div class="in"><h3>Realm of Heroes CRPG</h3><p>A party-based, real-time-with-pause cRPG in the Infinity Engine tradition. Godot 4.3.</p><span class="go">Enter the realm →</span></div>
      </a>
      <a href="{{ '/games/tabletop-rpg/' | relative_url }}" style="background-image:url('{{ '/assets/games/tabletop-still-intro.jpg' | relative_url }}')">
        <div class="in"><h3>Tabletop RPG</h3><p>A HeroQuest-inspired dungeon crawler with cartridges, fog of war and a Game Master mode.</p><span class="go">Open the box →</span></div>
      </a>
      <a href="{{ '/games/tabletop-rpg/midterms-2026/' | relative_url }}" style="background-image:url('{{ '/assets/games/storefront/tabletop-rpg-background.jpg' | relative_url }}');--accent:#e0b252">
        <div class="in"><h3>Midterms 2026</h3><p>Battle for the Hill: a standalone satirical Capitol dungeon adventure. Play in your browser or download the game.</p><span class="go">Enter the Capitol →</span></div>
      </a>
      <a href="{{ '/games/starfall-command/' | relative_url }}" style="background-image:url('{{ '/assets/games/rts/frontier-hunters-live.jpg' | relative_url }}');--accent:#6ee7b7">
        <div class="in"><h3>Starfall Command</h3><p>29-operation Ashfall Signal campaign with an interactive Play Decision Tree, 19 voiced 3D cutscenes, three skirmish factions, and a Godot map editor.</p><span class="go">Take command →</span></div>
      </a>
      <a href="{{ '/games/quest-warrior-dragon/' | relative_url }}" style="background-image:url('{{ '/assets/games/quest-warrior-dragon/05_world_map_alefgard_overworld.png' | relative_url }}');--accent:#00bcd4">
        <div class="in"><h3>Quest: Warrior Dragon</h3><p>An NES-authentic 2D console RPG across 29 maps in Alefgard with in-engine Stride AI and 100% verified BFS map completeness.</p><span class="go">Begin the quest →</span></div>
      </a>
      <a href="{{ '/games/fantasy-light-warriors/' | relative_url }}" style="background-image:url('{{ '/assets/elearning/jrpg-kgraph/part2/m7-s3-garland-boss-battle.png' | relative_url }}');--accent:#38bdf8">
        <div class="in"><h3>Fantasy: Light Warriors (WIP)</h3><p>A clean-room 8-bit 4-hero party JRPG in Godot 4 with 2-step shop interiors, 7 headless Cucumber suites, and a 12-milestone Act I AI playthrough.</p><span class="go">Lead the Light Warriors →</span></div>
      </a>
    </div>
  </section>

  <section class="game-collection" id="party-games" aria-labelledby="party-games-title">
    <h2 class="h2" id="party-games-title">Party Games</h2>
    <div class="hub">
      <a href="{{ '/games/party-game/' | relative_url }}" style="background-image:url('{{ '/assets/games/party-game/finale.jpg' | relative_url }}');--accent:#ec4899">
        <div class="in"><h3>RobOS Party Game</h3><p>An AI host runs trivia and mini games about your guests on the TV. Everyone plays using their phone.</p><span class="go">Start the party →</span></div>
      </a>
      <a href="{{ '/game-theater/' | relative_url }}" style="background-image:url('{{ '/assets/blog/game-theater/02-godot-hangman-match.png' | relative_url }}');--accent:#5ec8e5">
        <div class="in"><h3>Multiplayer Game Theater</h3><p>Create and play browser-based multiplayer games with friends. See how it works with Hangman.</p><span class="go">Explore Game Theater →</span></div>
      </a>
    </div>
  </section>
</div>

<section class="g-sec">
  <div class="wrap">
    <div class="panel-g">
      <p class="eyebrow">How these were made</p>
      <h2 class="h2">The game is data. The agents are the studio.</h2>
      <p class="sec-p">The games are described in the RobOS knowledge graph: heroes, monsters, maps, quests and rules as validated data. Agents generate the engine code from that model, then a test harness plays the finished game and records scenarios to video, so you review proof alongside the diff.</p>
      <div class="facts">
        <div><b>Playable</b><span>game scenarios</span></div>
        <div><b>Godot 4</b><span>engine</span></div>
        <div><b>Recorded</b><span>playthrough tests</span></div>
        <div><b>Apache-2.0</b><span>open source</span></div>
      </div>
      <p style="margin-top:26px"><a class="btn btn-ghost" href="{{ '/game-development/' | relative_url }}">How RobOS does game development</a></p>
    </div>
  </div>
</section>
