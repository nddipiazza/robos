---
layout: game
title: "Starfall Command Documentation"
permalink: /games/starfall-command/docs/
redirect_from:
  - /games/robos-rts/docs/
description: "Complete Starfall Command documentation featuring the interactive Campaign Play Decision Flow Tree with links to all 19 YouTube cutscene videos, the 29-mission Ashfall Signal guide, three-faction tech trees, controls, map editor, and bot API."
body_class: starfall-game
extra_css: /assets/starfall-command.css
accent: "#6ee7b7"
og_image: /assets/games/starfall-command/map-editor.webp
og_image_alt: "Starfall Command Documentation and Campaign Decision Flow Tree"
og_type: article
schema_type: TechArticle
keywords: "Starfall Command documentation, Ashfall Signal flow tree, Starfall Command cutscenes, RobOS RTS guide, Frontier Hunters map editor, Godot 4 RTS bot API"
---
{% assign sc_list = site.data.starfall_cutscenes.cutscenes %}
<div class="starfall">
  <nav class="starfall-nav" aria-label="Starfall Command Documentation">
    <div class="wrap">
      <a class="starfall-nav-name" href="{{ '/games/starfall-command/' | relative_url }}">&larr; Starfall Command</a>
      <div>
        <a href="#flow-tree">Cutscene Flow Tree</a>
        <a href="#video-index">All 19 Video Links</a>
        <a href="#campaign-guide">29-Mission Campaign &amp; Hub</a>
        <a href="#factions-and-controls">Factions &amp; Controls</a>
        <a href="#editor-and-bots">Map Editor, Bots &amp; Tests</a>
      </div>
    </div>
  </nav>

  <section class="starfall-section" style="border-top:0;padding-bottom:28px">
    <div class="wrap">
      <p class="starfall-label">Starfall Command &middot; Official Player &amp; Developer Manual</p>
      <h1 style="font-size:clamp(2.3rem,5vw,4rem)">Documentation &amp; Campaign Flow Tree</h1>
      <p class="starfall-lead" style="max-width:68ch">Trace every story milestone, branching dilemma, and permanent outcome across the 29-operation <strong>Ashfall Signal</strong> campaign—with direct links to all 19 widescreen 3D YouTube cutscenes—followed by complete guides for the flagship hub, asymmetric skirmish factions, controls, map editor, and bot SDK.</p>
      <div class="starfall-actions">
        <a class="btn" href="#flow-tree">Jump to Cutscene Flow Tree &darr;</a>
        <a class="btn btn-ghost" href="{{ '/projects/robos-rts/' | relative_url }}">Engine &amp; Faction Reference</a>
        <a class="btn btn-ghost" href="{{ '/projects/robos-rts-campaign/' | relative_url }}">29-Operation Mission Reference</a>
      </div>
    </div>
  </section>

  <!-- PROMINENT FLOW TREE WITH LINKS TO EVERY YOUTUBE CUTSCENE -->
  <section class="starfall-section" id="flow-tree" aria-labelledby="flow-tree-heading">
    <div class="wrap">
      <header class="starfall-section-head">
        <div>
          <p class="starfall-label">Interactive Campaign Story Graph &middot; 19 Voiced 3D Videos</p>
          <h2 id="flow-tree-heading">Ashfall Signal Cutscene &amp; Decision Flow Tree</h2>
        </div>
        <p>Every node below corresponds to a voiced real-time 3D scene in <code>RTSDecisionTreeConsole.gd</code>. Click any card to stream it in the embedded player, or click <strong>YouTube &nearr;</strong> to watch on YouTube.</p>
      </header>
      {% include starfall-decision-tree.html %}

      <div id="video-index" style="margin-top:38px;scroll-margin-top:78px">
        <h3 style="font-size:1.45rem;margin-bottom:8px">Complete Cutscene Video Directory (01–19)</h3>
        <p style="margin:0 0 14px">Direct YouTube video links, unlock prerequisites, and gameplay consequences for every cutscene along the campaign tree.</p>
        <div style="overflow-x:auto">
          <table class="sf-doc-index">
            <thead>
              <tr>
                <th>#</th>
                <th>Stage / Branch</th>
                <th>Cutscene Title</th>
                <th>Unlocked By</th>
                <th>Campaign &amp; Gameplay Impact</th>
                <th>YouTube Video</th>
              </tr>
            </thead>
            <tbody>
              {% for c in sc_list %}
              <tr>
                <td><code>{{ c.num }}</code></td>
                <td>{{ c.badge }}</td>
                <td><strong>{{ c.title }}</strong><br><span style="color:var(--starfall-muted);font-size:.8rem">{{ c.subtitle }} ({{ c.duration }})</span></td>
                <td>{{ c.trigger }}</td>
                <td>{{ c.consequence }}</td>
                <td><a href="{{ c.youtube_url }}" target="_blank" rel="noopener">&#9654; Watch ({{ c.duration }}) &nearr;</a></td>
              </tr>
              {% endfor %}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  </section>

  <!-- CAMPAIGN & FLAGSHIP HUB -->
  <section class="starfall-section" id="campaign-guide" aria-labelledby="campaign-guide-title">
    <div class="wrap">
      <header class="starfall-section-head">
        <div>
          <p class="starfall-label">Ashfall Signal &middot; MSV Starfall</p>
          <h2 id="campaign-guide-title">29-Operation Campaign &amp; Four-Deck Hub</h2>
        </div>
        <p>Progress from infantry-only raids on Vesper IV to commanding multi-front planetary assaults from the flagship <em>MSV Starfall</em>.</p>
      </header>

      <div class="starfall-routes" style="margin-top:0">
        <div class="starfall-route-card">
          <p class="starfall-label">Bridge &amp; Decision Console</p>
          <h3>Mission Select &amp; Mutators</h3>
          <p>Choose available operations across five routes on the holographic star map, toggle difficulty (<em>Casual</em>, <em>Normal</em>, <em>Hard</em>, <em>Brutal</em>) and campaign mutators, or open the Play Decision Tree to inspect or switch canonical branch choices.</p>
        </div>
        <div class="starfall-route-card">
          <p class="starfall-label">Bay 07 Armory &amp; Cantina</p>
          <h3>48 Refits &amp; 6 Mercenary Charters</h3>
          <p>Spend mission credits on permanent unit upgrades across 24 units in Bay 07, and sign mercenary charters (<em>Bracken Roadwardens</em>, <em>Ashfall Hellhounds</em>, <em>Vesper Ironbacks</em>, <em>Tarsus Rail Raiders</em>, <em>Deadfall Siege Battery</em>, <em>Duskwing Squadron</em>) for in-mission Contract Post drops.</p>
        </div>
        <div class="starfall-route-card">
          <p class="starfall-label">Science Deck Laboratory</p>
          <h3>20 Brood &amp; Concord Perks</h3>
          <p>Optional field pickups award Gnarl Brood Xenobiology and Aurelian Concord Relic samples, unlocking five two-choice research tiers per track—plus Seer Neral’s four-mission Concord Memory Crystal chain.</p>
        </div>
      </div>

      <section class="starfall-doc-playthrough" id="hold-for-dawn" aria-labelledby="hold-for-dawn-title">
        <div>
          <p class="starfall-label">Full Mission Walkthrough</p>
          <h3 id="hold-for-dawn-title" style="font-size:1.55rem">Operation 03: Hold for Dawn</h3>
          <p>Watch the opening economy, bridge patrols, all three timed militia rescues (17:30, 14:00, and 9:00), and the Rampart evacuation touchdown.</p>
          <div class="starfall-actions">
            <a class="starfall-link" href="{{ '/projects/robos-rts/#hold-for-dawn-rescue-guide' | relative_url }}">Rescue timing guide &rarr;</a>
            <a class="starfall-link" href="{{ '/projects/robos-rts-campaign/' | relative_url }}">All 29 mission objectives &rarr;</a>
          </div>
        </div>
        {% include starfall-hold-for-dawn-video.html %}
      </section>
    </div>
  </section>

  <!-- FACTIONS, ECONOMY & CONTROLS -->
  <section class="starfall-section" id="factions-and-controls" aria-labelledby="factions-controls-title">
    <div class="wrap">
      <header class="starfall-section-head">
        <div>
          <p class="starfall-label">Battlefield Systems</p>
          <h2 id="factions-controls-title">Factions, Skirmish Maps &amp; Controls</h2>
        </div>
        <p>Deterministic 64-tick simulation with high-ground sight, stealth detection, liftoff buildings, living ground, and Resonator power networks.</p>
      </header>
      <div class="grid3">
        <a class="card" href="{{ '/projects/robos-rts/#run-it' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/book.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Launch &amp; Quick Controls</h3><p>Start from installer or source, switch Standard vs. Grid hotkeys (QWERT / ASDFG / ZXCVB), pause/resume matches with F8, and inspect controls with F1.</p><span class="go">Read guide &rarr;</span></a>
        <a class="card" href="{{ '/projects/robos-rts/#factions' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/target.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Three Asymmetric Factions</h3><p>Meridian Guard attachments &amp; liftoff halls, Gnarl Brood morphing Foragers &amp; living ground, and Aurelian Concord Resonator power fields &amp; shields.</p><span class="go">Unit &amp; structure tables &rarr;</span></a>
        <a class="card" href="{{ '/projects/robos-rts/#skirmish-maps' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/mountain.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Skirmish Maps &amp; Fog of War</h3><p>Compare Frontier Hunters (256&times;256), Iron Narrows, and Glassline Basin—high-ground vision, brush cover, watch stations, and Shale Barriers.</p><span class="go">Compare maps &rarr;</span></a>
      </div>
    </div>
  </section>

  <!-- MAP EDITOR, BOTS & TESTS -->
  <section class="starfall-section" id="editor-and-bots" aria-labelledby="editor-bots-title">
    <div class="wrap">
      <header class="starfall-section-head">
        <div>
          <p class="starfall-label">Modding, Scripting &amp; Verification</p>
          <h2 id="editor-bots-title">Map Editor, Bot SDK &amp; Gameplay Tests</h2>
        </div>
        <p>Author JSON-LD battlefields, drive matches through the HTTP/Python SDK, and run headless or rendered Cucumber and campaign verification suites.</p>
      </header>
      <div class="grid3">
        <a class="card" href="{{ '/projects/robos-rts/#map-editor' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/mountain.svg" alt="" width="48" height="48" loading="lazy"></div><h3>JSON-LD Map Editor</h3><p>Paint terrain and cliffs, flood-fill regions, place rich crystal and aether deposits, validate pathing, undo/redo, and playtest immediately.</p><span class="go">Open editor guide &rarr;</span></a>
        <a class="card" href="{{ '/projects/robos-rts/#scripting-and-bots' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/robot.svg" alt="" width="48" height="48" loading="lazy"></div><h3>HTTP Control API &amp; Python SDK</h3><p>Query fog-honest player observations (<code>get_observation(player=1)</code>), issue unit orders, and build custom RTS bots in Python.</p><span class="go">Open Bot API &rarr;</span></a>
        <a class="card" href="{{ '/projects/robos-rts/#tests' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/check.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Gameplay Tests &amp; Cutscene Renderer</h3><p>Run Cucumber E2E scenarios, 29-mission campaign route checks, frame-budget benchmarks, and 1920&times;1080 cutscene rendering.</p><span class="go">Open test reference &rarr;</span></a>
      </div>

      <div class="doc-list" style="margin-top:42px">
        <div>
          <h3>Deep References &amp; Engineering Devlogs</h3>
          <a href="{{ '/projects/robos-rts/' | relative_url }}"><b>Starfall Command full player &amp; engine reference</b><span>&rarr;</span></a>
          <a href="{{ '/projects/robos-rts-campaign/' | relative_url }}"><b>29-operation Ashfall Signal campaign &amp; mercenary reference</b><span>&rarr;</span></a>
          <a href="{{ '/projects/starfall-sc2-roadmap/' | relative_url }}"><b>100-point RTS mechanics roadmap reference</b><span>&rarr;</span></a>
          <a href="{{ '/blog/starfall-command-cinematics-and-campaign-hub/' | relative_url }}"><b>Flagship hub, 3D cutscenes &amp; Qwen3-TTS voice synthesis devlog</b><span>&rarr;</span></a>
          <a href="{{ '/blog/starfall-command-hold-for-dawn/' | relative_url }}"><b>Hold for Dawn mission design &amp; recorded victory</b><span>&rarr;</span></a>
          <a href="{{ '/blog/starfall-command-the-last-road/' | relative_url }}"><b>The Last Road convoy mission devlog</b><span>&rarr;</span></a>
          <a href="{{ '/games/starfall-command/#balance-council' | relative_url }}"><b>Balance Council report intake</b><span>&rarr;</span></a>
        </div>
      </div>
    </div>
  </section>
</div>
<script src="{{ '/assets/starfall-decision-tree.js' | relative_url }}" defer></script>
