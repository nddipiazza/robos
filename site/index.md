---
layout: default
title: RobOS
description: "RobOS is one open-source app suite built to replace the apps you pay for, one at a time, on one knowledge graph. Then it keeps and reuses what AI makes, so every new app needs less AI and less electricity."
permalink: /
body_class: landing
extra_css: /assets/landing.css
og_image: /assets/og.png
og_image_width: 1200
og_image_height: 630
og_image_alt: "RobOS — One open-source app suite to replace them all. Then need less AI."
keywords: "RobOS, Rowbose, rowbose.com, open-source app suite, replace paid apps, open-source alternatives, knowledge graph, KGraph, context engineering, AI energy use, reuse AI output, Skill Commons, Audio Player, Movie Player, eReader, RobOS Media Server, Household calendars, shopping lists, tax estimates, Godot 4 AI games, RobOS Mobile, software development toolset, coding agents"
---
<section class="l-hero">
  <div class="wrap l-hero-grid">
    <div>
      <a class="pill" href="#vision"><b>The plan</b> · Replace everything, then need less AI →</a>
      <h1>One open-source app suite <em>to replace them all.</em></h1>
      <p class="lead">Plan, build, test, and review software. Manage household calendars, keep shopping lists, and estimate federal taxes. Use the free, open-source apps as they come or customize them.</p>
      <ul class="l-three">
        <li><b>Replace</b> paid apps with free, local ones ({{ site.apps | size }} so far)</li>
        <li><b>Customize</b> any app by describing the change</li>
        <li><b>Reuse</b> what AI built once, instead of asking it again</li>
      </ul>
      <a class="l-quick" href="{{ '/using-robos-wizard/' | relative_url }}"><span class="l-quick-ic" aria-hidden="true">?</span><span><b>New here? Click here for a quick start</b><small>A few questions, then a guide made for you: install steps, the apps to try first, what to read next</small></span><span class="l-quick-go" aria-hidden="true">→</span></a>
      <div class="cta">
        <a class="btn" data-dl-href data-win="{{ site.data.release.url }}" data-win-asset="RobOS-v{{ site.data.release.version }}-Windows-Setup.exe" data-release-tag="{{ site.data.release.tag }}" data-mac="/download/#linux-distro" data-linux="{{ site.data.release.url }}" data-linux-asset="RobOS-v{{ site.data.release.version }}-Linux-amd64.deb" href="{{ '/download/' | relative_url }}"><span class="btn-ic" style="--ic:url(/assets/icons/download.svg)" aria-hidden="true"></span> <span data-dl-label>Download RobOS</span></a>
        <a class="btn btn-ghost" href="#suites">Explore the apps</a>
      </div>
      <p class="sub">Free &amp; open source · macOS, Linux, Windows · <a href="{{ '/download/' | relative_url }}">Other install options</a></p>
    </div>

    <ul class="l-mosaic" aria-label="Apps in the RobOS suite">
      <li class="l-mosaic-dev"><a href="{{ '/build-apps/' | relative_url }}"><img src="{{ '/assets/build-apps/shots/planner-3-generated.jpg' | relative_url }}" alt="" width="1600" height="1135"><span>Software Development Toolset</span></a></li>
      <li><a href="#household"><img src="{{ '/assets/family-finances/02-accounts.png' | relative_url }}" alt="" width="1440" height="1185"><span>Household · Calendars, shopping lists &amp; taxes</span></a></li>
      <li class="l-mosaic-media"><a href="#media"><img src="{{ '/assets/landing/tiles/media.jpg' | relative_url }}" alt="" width="800" height="600"><span>Music, movies, and books</span></a></li>
      <li><a href="{{ '/voice-prompt/' | relative_url }}"><img src="{{ '/assets/images/screenshots/robos-voice-hud-bubble-command.png' | relative_url }}" alt="" width="760" height="1040"><span>RobOS Voice Assistant <small>2026 · Recognizes your voice</small></span></a></li>
      <li class="l-mosaic-split l-mosaic-games">
        <a href="{{ '/games/#video-games' | relative_url }}"><img src="{{ '/assets/games/tabletop-still-intro.jpg' | relative_url }}" alt="" width="1280" height="720"><span>Video Games</span></a>
        <a href="{{ '/games/#party-games' | relative_url }}"><img src="{{ '/assets/games/party-game/finale.jpg' | relative_url }}" alt="" width="1280" height="720"><span>Party Games</span></a>
      </li>
      <li class="l-mosaic-split"><a href="{{ '/security/' | relative_url }}" aria-label="Passwords, hardware keys and VPN"><img src="{{ '/assets/landing/tiles/security.jpg' | relative_url }}" alt="" width="800" height="600"></a><a href="{{ '/p2p/' | relative_url }}" aria-label="Private mesh across all your machines"><img src="{{ '/assets/landing/tiles/mesh.jpg' | relative_url }}" alt="" width="800" height="600"></a><p class="l-mosaic-label"><a href="{{ '/security/' | relative_url }}">Passwords, hardware keys, VPN</a> &amp; <a href="{{ '/p2p/' | relative_url }}">private mesh</a></p></li>
      <li><a href="{{ '/home-assistant-voice/' | relative_url }}"><img src="{{ '/assets/landing/tiles/home.jpg' | relative_url }}" alt="" width="800" height="600"><span>Smart home: lights, speakers &amp; voice</span></a></li>
      <li><a href="{{ '/mobile/' | relative_url }}"><img src="{{ '/assets/landing/tiles/phone.jpg' | relative_url }}" alt="" width="800" height="600"><span>RobOS Mobile</span></a></li>
      <li class="l-mosaic-new"><a class="l-mosaic-more" href="{{ '/apps/' | relative_url }}"><span>More apps</span><b aria-hidden="true">→</b></a><a href="{{ '/build-apps/' | relative_url }}"><b aria-hidden="true">+</b><span>Add your own app</span></a></li>
    </ul>
  </div>
</section>

<section class="l-media" id="media" aria-labelledby="media-title">
  <div class="wrap">
    <h2 class="h2" id="media-title">Music, movies, and books</h2>
    <p class="sec-p">Three apps for your own media. Play music, watch movies and TV, or pick up a book from your files or a shared library.</p>
    <div class="l-media-grid">
      <a class="card suite" href="{{ '/audio-player/' | relative_url }}">
        <div class="suite-shot"><img src="{{ '/assets/landing/media/audio-library.webp' | relative_url }}" alt="Audio Player library with album artwork and a playback queue" width="840" height="516" loading="lazy"></div>
        <div class="suite-body"><h3>Audio Player <span aria-hidden="true">→</span></h3><p>Browse your music, build playlists, and play on your computer or a Google Cast speaker.</p></div>
      </a>
      <a class="card suite" href="{{ '/movie-player/' | relative_url }}">
        <div class="suite-shot"><img src="{{ '/assets/landing/media/movie-library.webp' | relative_url }}" alt="Movie Player on Roku showing a featured movie and poster rows" width="840" height="473" loading="lazy"></div>
        <div class="suite-body"><h3>Movie Player <span aria-hidden="true">→</span></h3><p>Browse films and TV by show and season, resume where you stopped, and watch on Roku.</p></div>
      </a>
      <a class="card suite" href="{{ '/ereader/' | relative_url }}">
        <div class="suite-shot"><img src="{{ '/assets/landing/media/book-library.webp' | relative_url }}" alt="eReader showing a book series in reading order" width="840" height="525" loading="lazy"></div>
        <div class="suite-body"><h3>eReader <span aria-hidden="true">→</span></h3><p>Read EPUB, PDF, and Kindle books, listen to audiobooks, and keep series in reading order.</p></div>
      </a>
    </div>
    <div class="l-media-server">
      <img src="{{ '/assets/icons/media-server.svg' | relative_url }}" alt="" width="32" height="32" loading="lazy">
      <div><h3>One library across your devices</h3><p>RobOS Media Server indexes your collection on one machine and streams it to your apps over your home network.</p></div>
      <a href="{{ '/media-server/' | relative_url }}">Explore Media Server <span aria-hidden="true">→</span></a>
    </div>
  </div>
</section>

<section class="alt" id="suites" aria-labelledby="suites-title">
  <div class="wrap">
    <div class="l-suite-heading">
      <div>
        <h2 class="h2" id="suites-title">Explore the app suite</h2>
        <p class="sec-p">Find tools for software development, everyday household tasks, entertainment, and more.</p>
      </div>
      <a class="btn btn-ghost" href="{{ '/apps/' | relative_url }}">Browse all apps <span aria-hidden="true">→</span></a>
    </div>
    <div class="l-suite-overview">
      <a class="card" href="{{ '/build-apps/' | relative_url }}"><h3>Software Development Toolset <span aria-hidden="true">→</span></h3><p>Plan tasks, work with your preferred coding agent, run tests, and review changes before opening a pull request.</p></a>
      <article class="card" id="household">
        <h3>Household</h3>
        <p>Set up Google Calendar in Thunderbird, keep shopping lists by store, and review tax documents for a federal estimate.</p>
        <ul class="l-suite-links">
          <li><a href="{{ '/google-calendar/' | relative_url }}">Calendars</a></li>
          <li><a href="{{ '/shopping-lists/' | relative_url }}">Shopping lists</a></li>
          <li><a href="{{ '/family-finances/#estimate' | relative_url }}">Tax estimates</a></li>
        </ul>
      </article>
      <article class="card">
        <h3>Games</h3>
        <p>Play RPGs and strategy games, or get friends together for a game night.</p>
        <ul class="l-suite-links">
          <li><a href="{{ '/games/#video-games' | relative_url }}">Video Games</a></li>
          <li><a href="{{ '/games/#party-games' | relative_url }}">Party Games</a></li>
        </ul>
      </article>
      <a class="card" href="{{ '/smart-home/' | relative_url }}"><h3>Smart home <span aria-hidden="true">→</span></h3><p>Work with lights, speakers, TVs, and cameras on your own network.</p></a>
      <a class="card" href="{{ '/security/' | relative_url }}"><h3>Security and privacy <span aria-hidden="true">→</span></h3><p>Use password tools, hardware keys, VPN sandboxes, and private networking.</p></a>
      <a class="card" href="{{ '/elearning/' | relative_url }}"><h3>eLearning <span aria-hidden="true">→</span></h3><p>Take or author courses with hands-on labs, quizzes, and certificates.</p></a>
    </div>
    <div class="l-business">
      <h3>Business apps</h3>
      <ul>
        <li><a href="{{ '/point-of-sale/' | relative_url }}">Point of Sale</a> for shops, cafés, and bars</li>
        <li><a href="{{ '/auto-center/' | relative_url }}">Auto Center</a> for repair shops and vehicle owners</li>
      </ul>
    </div>
  </div>
</section>

<section id="vision">
  <div class="wrap">
    <p class="eyebrow">The vision</p>
    <h2 class="h2">One suite to replace them all. Then less AI, not more.</h2>
    <p class="sec-p">Most of us pay for dozens of apps that don't talk to each other, and each new one gets written from scratch again, more and more often by a giant AI model in a data center. RobOS takes the other road, in two moves.</p>
    <div class="l-moves">
      <div class="card l-move">
        <span class="l-move-tag is-now">Move 1 · Happening now</span>
        <h3>Replace everything, slowly</h3>
        <p>One open-source suite on one knowledge graph, growing app by app until it covers the software you rely on. Each replacement is free, keeps your data on your machine and can be reshaped by describing the change.</p>
        <ul class="l-swaps" aria-label="Examples of what RobOS replaces">
          <li><span>Per-seat developer tools</span><a href="{{ '/build-apps/' | relative_url }}">Software Development Toolset</a></li>
          <li><span>Calendar, shopping list, and tax apps</span><a href="#household">Household</a></li>
          <li><span>Separate music, movie, and reading apps</span><a href="#media">RobOS media apps</a></li>
          <li><span>Vendor smart-home and TV apps</span><a href="{{ '/smart-home/' | relative_url }}">Smart Home &amp; Smart TV</a></li>
          <li><span>Paid course platforms</span><a href="{{ '/elearning/' | relative_url }}">eLearning</a></li>
        </ul>
        <a class="go" href="{{ '/apps/' | relative_url }}">Browse all {{ site.apps | size }} apps →</a>
      </div>
      <div class="card l-move">
        <span class="l-move-tag is-next">Move 2 · The future</span>
        <h3>Need less AI over time</h3>
        <p>Every time AI solves a problem, the answer costs electricity, and today the same problems get solved again and again. RobOS keeps what AI produces, the code, the knowledge graph and the tests, so the next person reuses it instead of asking again. Built once, an app runs with no AI at all.</p>
        <ol class="l-loop" aria-label="The reuse loop">
          <li><b>Solve once.</b> AI builds a piece that does not exist yet.</li>
          <li><b>Keep it.</b> Code, graph and tests are stored and shared.</li>
          <li><b>Reuse it.</b> The next app snaps it in, with no AI call.</li>
          <li><b>AI only for what is new,</b> on a small model on your own computer.</li>
        </ol>
        <a class="go" href="{{ '/future/' | relative_url }}">See the future: The Skill Commons →</a>
      </div>
    </div>
    <figure class="l-vision-fig">
      <img src="{{ '/assets/landing/vision-roadmap.jpg' | relative_url }}" alt="The RobOS plan in two moves. Move 1, replace everything, slowly: paid apps are swapped one by one for RobOS apps such as Point of Sale, Auto Center, Household finances, Audio and Movie Player and developer tools, plus the next app you describe. Every app is built once and kept. Move 2, need less AI over time: AI solves a task once, the output is stored as code, graph and tests, the next time it is reused with no AI call, and AI is used only for what is truly new. AI calls, and electricity, per task fall over time, with a small AI on your own computer." width="1376" height="768" loading="lazy">
    </figure>
    <p class="l-note">Move 1 ships today. Move 2 is a proposal: RobOS already keeps AI's work as code, KGraph nodes, skills and tests, and runs local models through Ollama, but the shared catalog and the small-model assembler are not built yet. <a href="{{ '/future/#is-this-real' | relative_url }}">What exists today, and what doesn't →</a></p>
  </div>
</section>

<section class="alt" id="product">
  <div class="wrap">
    <p class="eyebrow">Three ways to use RobOS</p>
    <h2 class="h2">Use the apps. Change them. Build new ones.</h2>
    <p class="sec-p">Every app in the suite is described in a knowledge graph (KGraph): what it is, how it works and how to test it. That one description is what lets you go from using an app, to reshaping it, to building one that did not exist.</p>
    <div class="grid3">
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/desktop.svg" alt="" width="48" height="48" loading="lazy"></div><h3>1. Use the suites</h3><p>Ready-made apps for media, home, work, and play. They run on your machine, keep your data local and need no subscription.</p><a class="go" href="#suites">See the suites →</a></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/tools.svg" alt="" width="48" height="48" loading="lazy"></div><h3>2. Customize any app</h3><p>Describe the change you want. It becomes an edit to the app's KGraph, an agent builds it, and tests prove it before you keep it.</p><a class="go" href="#customize">What you can change →</a></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/wizard.svg" alt="" width="48" height="48" loading="lazy"></div><h3>3. Build a new app</h3><p>Describe an app, or import what you already have. RobOS models it in the KGraph and routed agents build it, the same way the suites were built.</p><a class="go" href="#build">How apps get built →</a></div>
    </div>

    <div class="ask l-ask" data-tabs>
      <div class="tabs" role="tablist" aria-label="Examples">
        <button type="button" role="tab" id="t-custom" aria-selected="true" aria-controls="p-custom">Customize an app</button>
        <button type="button" role="tab" id="t-new" aria-selected="false" aria-controls="p-new">Build a new app</button>
        <button type="button" role="tab" id="t-dj" aria-selected="false" aria-controls="p-dj">Use an AI feature</button>
      </div>

      <div class="panel" role="tabpanel" id="p-custom" aria-labelledby="t-custom">
        <div class="ask-app"><span><b>Household</b> · change the app</span><span class="tag">Example</span></div>
        <div class="prompt">Add an allowance envelope for each kid that tops up every Friday and shows on the accounts page.<small>Ctrl+↵ submit</small></div>
        <div class="ask-go"><span>✦ Plan the change</span></div>
        <div class="out">
          <p class="out-h">The change lands in the app's knowledge graph first</p>
          <ul class="nodes">
            <li><b>+</b> Envelope</li><li><b>+</b> TopUpSchedule</li><li><b>~</b> AccountsPage</li><li><b>+</b> test: Friday top-up</li>
          </ul>
          <p class="meta">An agent builds it on a branch, runs the app headlessly and hands back a narrated walkthrough. You keep it or throw it away.</p>
        </div>
      </div>

      <div class="panel" role="tabpanel" id="p-new" aria-labelledby="t-new" hidden>
        <div class="ask-app"><span><b>App Wizard</b> · build from context</span><span class="tag">Example</span></div>
        <div class="prompt">A tracker for our community garden: plots, who waters what this week, and a harvest log.<small>Ctrl+↵ submit</small></div>
        <div class="ask-go"><span>✦ Model the app</span></div>
        <div class="out">
          <p class="out-h">A KGraph comes first: what it is, how it works, how to test it</p>
          <ul class="nodes">
            <li><b>app</b> Garden Club</li><li>Plot</li><li>Member</li><li>WateringShift</li><li>Harvest</li><li><b>screens</b> 4</li><li><b>tests</b> 6</li>
          </ul>
          <p class="meta">Then routed agents write the code and the tests prove it works. Edit the graph later and rebuild.</p>
        </div>
      </div>

      <div class="panel" role="tabpanel" id="p-dj" aria-labelledby="t-dj" hidden>
        <div class="ask-app"><span><b>Audio Player</b> · Virtual DJ</span><span class="tag live">Ships today</span></div>
        <div class="prompt">Big loud radio host<small>Ctrl+↵ submit</small></div>
        <div class="ask-go"><span>✦ Start DJ</span></div>
        <div class="out">
          <p class="out-h">An optional AI feature inside an app: the agent writes an intro for each song</p>
          <blockquote>“That was Miles taking his sweet time. Keep that coffee warm, because up next it gets a little darker.”</blockquote>
          <p class="meta">Spoken with RobOS Voice between songs. Leave it off and the Audio Player is an ordinary music player. Example line.</p>
        </div>
      </div>
    </div>
  </div>
</section>


<section class="alt" id="customize">
  <div class="wrap">
    <p class="eyebrow">Customize existing apps</p>
    <h2 class="h2">Every app is a starting point</h2>
    <p class="sec-p">Because each app is described in the KGraph, a change is a request, not a rewrite. Describe it in plain words; RobOS turns it into an edit to the graph, an agent implements it on a branch, and tests and a narrated walkthrough show you the result before you keep it.</p>
    <div class="asks">
      <div class="card"><div class="app">Audio Player</div><q>Put my most-played albums on the library home screen.</q><p>A shortcut to favorite albums using local playback history.</p></div>
      <div class="card"><div class="app">Household</div><q>Flag any subscription that went up in price since last year.</q><p>A new check over your reconciled transactions.</p></div>
      <div class="card"><div class="app">eLearning</div><q>Show my unfinished labs when I open a course.</q><p>A course view organized around the work you still have to do.</p></div>
      <div class="card"><div class="app">Tabletop RPG</div><q>Add a side quest for tonight with a talking wolf in it.</q><p>New content for a game whose rules already live in the graph.</p></div>
      <div class="card"><div class="app">Developer suite</div><q>Show which services a pull request touches before I review it.</q><p>A new panel for the developer apps, from the same graph.</p></div>
      <div class="card"><div class="app">Any app</div><q>Make the text bigger and put the buttons I use most on the left.</q><p>Small changes count too. You decide what your copy of the app looks like.</p></div>
    </div>
    <p class="l-note">These are example requests. How well a change goes depends on the agent you use, and you review the evidence before you keep anything.</p>
  </div>
</section>

<section id="ai">
  <div class="wrap">
    <p class="eyebrow">AI-powered features, always optional</p>
    <h2 class="h2">Inside the apps, AI is an extra you switch on</h2>
    <p class="sec-p">Apart from building and changing apps, many actions inside the apps have optional AI-powered features. Each one hands your request to the agent you choose, along with the slice of the KGraph it needs, so the answer is about your data. Leave them off and the apps work the same.</p>
    <div class="l-show">
      <div>
        <p class="eyebrow" style="margin-bottom:8px">Example · Audio Player</p>
        <h3>Create a Virtual DJ</h3>
        <p>Describe a host, and the agent writes a short intro for each song a few songs ahead. RobOS Voice speaks it between songs, on your desk or on a Google Cast speaker. The same player can build an AI Playlist from a description of a mood.</p>
        <ul class="ticks"><li>Off unless you turn it on</li><li>Pick the agent, the voice and how often it talks</li><li>Works from your own library, not a streaming catalog</li></ul>
        <p style="margin-top:22px"><a style="color:var(--accent);font-weight:600" href="{{ '/blog/audio-player-virtual-dj/' | relative_url }}">Read how we built it →</a></p>
      </div>
      <div class="l-shots">
        <figure><img src="{{ '/assets/audio-player/virtual-dj-volume.jpg' | relative_url }}" alt="Virtual DJ dialog with the AI agent set to Antigravity, the DJ described as a big loud radio host, a voice, how often the DJ talks and a DJ volume slider at 150% of the music" width="640" height="500" loading="lazy"><figcaption>The Virtual DJ dialog: pick an agent, describe your DJ, choose a voice.</figcaption></figure>
      </div>
    </div>
    <div class="l-grid4">
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/gear.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Optional, never required</h3><p>The apps work without AI. AI features are buttons you choose to press, and the API mode for quick requests is off until you turn it on.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/robot.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Your agent, your account</h3><p>RobOS runs the agent CLI you already signed in to, or a local Ollama model. No new subscription.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/dna.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Grounded in your graph</h3><p>The agent gets the part of the KGraph it needs, so it answers about your data instead of guessing.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/shield.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Guarded by default</h3><p>A prompt security guard checks every request for secrets, personal data and prompt injection before it leaves the app.</p></div>
    </div>
  </div>
</section>

<div class="logos"><div class="wrap">Optional AI features use the agent you already have, or none at all<div><span>Claude Code</span><span>OpenAI Codex</span><span>GitHub Copilot</span><span>Gemini CLI · Antigravity</span><span>Local models via Ollama</span></div></div></div>

<section class="alt" id="build">
  <div class="wrap">
    <p class="eyebrow">Build new apps from context</p>
    <h2 class="h2">Describe it once. The graph does the remembering.</h2>
    <p class="sec-p">Behind every RobOS app is a KGraph: a standard description of what exists, how it behaves and how to verify it. That is context engineering made durable. With the context written down, building and rebuilding is cheap work that routed, lower-cost models can carry, every change comes back with proof, and the result is kept, so the same work never has to be generated twice.</p>
    <ol class="l-steps">
      <li><b>Describe</b><span>A sentence, a sketch, or an import of the repos, APIs, databases and docs you already have.</span></li>
      <li><b>Model</b><span>RobOS turns it into KGraph nodes: entities, screens, rules and the tests that define "working".</span></li>
      <li><b>Build</b><span>Agents get only the slice they need and write the code on a branch.</span></li>
      <li><b>Prove</b><span>The real app runs headlessly; you get a narrated walkthrough and test evidence to review.</span></li>
    </ol>
    <div class="cta l-build-cta"><a class="btn" href="{{ '/build-apps/' | relative_url }}">Read the Build apps guides</a><a class="btn btn-ghost" href="{{ '/build-apps/solo/' | relative_url }}">On your own</a><a class="btn btn-ghost" href="{{ '/build-apps/teams/' | relative_url }}">As a team</a></div>

    <div class="player" id="hero-player" data-slides="{{ site.data.hero.slides | size }}">
      <div class="player-frame">
        <div class="player-bar">
          <i></i><i></i><i></i><span>One change, from idea to merged PR, in the real RobOS apps</span>
          <button type="button" class="watch" id="hero-watch" aria-pressed="false">▶ Watch the full recording</button>
        </div>
        <div class="stage" id="hero-stage" tabindex="0" role="group" aria-roledescription="slideshow" aria-label="Walkthrough slides. Click or press space to pause or resume, arrow keys to step.">
          {%- for s in site.data.hero.slides %}
          <img class="slide{% if forloop.first %} is-active{% endif %}" src="{{ '/assets/hero/slides/' | append: s.file | relative_url }}" data-step="{{ s.step }}" data-dwell="{{ s.dwell }}" alt="{{ s.alt | escape }}" width="1280" height="720" loading="lazy">
          {%- endfor %}
          <video id="hero-video" class="player-video" hidden controls muted loop playsinline preload="none" poster="{{ '/assets/hero/poster.jpg' | relative_url }}" aria-label="Recording of RobOS taking one task from creation, through implementation, review and CI, to a merged pull request">
            <source src="{{ '/assets/hero/hero.webm' | relative_url }}" type="video/webm">
            <source src="{{ '/assets/hero/hero.mp4' | relative_url }}" type="video/mp4">
          </video>
          <div class="stage-state" aria-hidden="true">Paused</div>
          <div class="stage-progress" aria-hidden="true"><i></i></div>
        </div>
        <div class="player-controls" id="hero-controls" role="group" aria-label="Slideshow controls">
          <button type="button" class="ctl ctl-play" id="hero-play" aria-pressed="false" aria-label="Pause slideshow" title="Pause (space)">
            <svg class="ic-pause" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path fill="currentColor" d="M3.5 2h3v12h-3zM9.5 2h3v12h-3z"/></svg>
            <svg class="ic-play" viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path fill="currentColor" d="M4 2l10 6-10 6z"/></svg>
            <span class="ctl-label">Pause</span>
          </button>
          <button type="button" class="ctl" id="hero-prev" aria-label="Previous slide" title="Previous (left arrow)">
            <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M10 3L5 8l5 5"/></svg>
          </button>
          <button type="button" class="ctl" id="hero-next" aria-label="Next slide" title="Next (right arrow)">
            <svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" d="M6 3l5 5-5 5"/></svg>
          </button>
          <span class="count" id="hero-count" aria-live="off">1 / {{ site.data.hero.slides | size }}</span>
          <label class="ctl-speed" for="hero-speed">Time per slide
            <select id="hero-speed">
              <option value="1">Normal</option>
              <option value="1.5" selected>Longer</option>
              <option value="2">Much longer</option>
              <option value="3">Longest</option>
            </select>
          </label>
        </div>
      </div>
      <ol class="steps" aria-label="Steps">
        {%- for c in site.data.hero.chapters %}
        <li><button type="button" data-step="{{ c.step }}" data-start="{{ c.start }}"><b>{{ forloop.index }}</b><span>{{ c.title }}</span></button></li>
        {%- endfor %}
      </ol>
      <p class="player-note">Recorded from the real apps. GitHub, the coding agent and CI results are scripted stand-ins; the repository, tests, diff and evidence are real.</p>
    </div>
  </div>
</section>

<section id="platform">
  <div class="wrap">
    <p class="eyebrow">Under the hood</p>
    <h2 class="h2">One knowledge graph behind every app</h2>
    <p class="sec-p">The same platform that builds the suites is in your hands: the graph, the importers, the agent runner and the review tools. Developers still get the full lifecycle, from planning to merge, with semantic diffs and IDE review.</p>
    <div class="grid3">
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/dna.svg" alt="" width="48" height="48" loading="lazy"></div><h3>One standard KGraph format</h3><p>A single schema for every app, service, contract, schema, runbook and test. Whatever it is, it has a node and a known shape.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/import.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Import anything</h3><p>A KGraph parser and import skills pull in repos, APIs, databases, docs and tickets and turn them into linked entries.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/viewer.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Viewer, editor, e-learning</h3><p>Every node gets a viewer, a form editor, generated documentation and e-learning, all customizable to your domain.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/film.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Proof, not promises</h3><p>Agents run the real app headlessly and hand back a narrated walkthrough and test evidence, so you review what happened rather than guess.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/check.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Review you can understand</h3><p>The graph knows what a change should touch, so review starts from intent: semantic diffs, inline comments, and IntelliJ or VS Code when you want them.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="/assets/icons/shield.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Safe by construction</h3><p>Disposable sandboxes, the prompt security guard and a full audit log keep agents inside the lines.</p></div>
    </div>
    <ul class="integ">
      <li><img src="https://cdn.simpleicons.org/github" alt="" loading="lazy" onerror="this.remove()">GitHub</li>
      <li><img src="https://cdn.simpleicons.org/gitlab" alt="" loading="lazy" onerror="this.remove()">GitLab</li>
      <li><img src="https://cdn.simpleicons.org/googledrive" alt="" loading="lazy" onerror="this.remove()">Google Drive</li>
      <li><img src="https://cdn.simpleicons.org/googlehome" alt="" loading="lazy" onerror="this.remove()">Google Cast</li>
      <li><img src="https://cdn.simpleicons.org/ollama" alt="" loading="lazy" onerror="this.remove()">Ollama</li>
      <li><img src="https://cdn.simpleicons.org/postgresql" alt="" loading="lazy" onerror="this.remove()">PostgreSQL</li>
      <li><img src="https://cdn.simpleicons.org/mongodb" alt="" loading="lazy" onerror="this.remove()">MongoDB</li>
      <li><img src="https://cdn.simpleicons.org/elasticsearch" alt="" loading="lazy" onerror="this.remove()">Elasticsearch</li>
      <li><img src="https://cdn.simpleicons.org/apachetika" alt="" loading="lazy" onerror="this.remove()">Apache Tika</li>
      <li><img src="https://cdn.simpleicons.org/docker" alt="" loading="lazy" onerror="this.remove()">Docker</li>
      <li><img src="https://cdn.simpleicons.org/jira" alt="" loading="lazy" onerror="this.remove()">Jira</li>
      <li class="more">and many more</li>
    </ul>
  </div>
</section>

<section class="alt" id="make-money">
  <div class="wrap">
    <p class="eyebrow">Make money with RobOS</p>
    <h2 class="h2">Start a small software business on top of it</h2>
    <p class="sec-p">RobOS is free and open source, which makes it a ready-made foundation for a services company. Use the existing apps as your starting inventory, customize them for each customer, and earn from the gap between what customers pay for old software and what it now costs you to replace it.</p>
    <div class="grid3">
      <div class="card"><div class="ic"><img class="ic-img" src="{{ '/assets/icons/building.svg' | relative_url }}" alt="" width="48" height="48" loading="lazy"></div><h3>1. Set up an LLC</h3><p>Form a small company that owns the customer relationships, the contracts and your extensions. RobOS stays open source, and your business is the work you do on top of it.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="{{ '/assets/icons/tools.svg' | relative_url }}" alt="" width="48" height="48" loading="lazy"></div><h3>2. Take, extend or build apps</h3><p>Start from an existing RobOS app, ask for the changes a customer needs, or build a new one from a KGraph. Routed, cheaper models do the bulk of the work, so your margin stays healthy.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="{{ '/assets/icons/route.svg' | relative_url }}" alt="" width="48" height="48" loading="lazy"></div><h3>3. Migrate customers over</h3><p>Import the systems customers run today into the graph, so moving them onto the RobOS-based version is documented and testable.</p></div>
      <div class="card"><div class="ic"><img class="ic-img" src="{{ '/assets/icons/money.svg' | relative_url }}" alt="" width="48" height="48" loading="lazy"></div><h3>4. Sell support contracts</h3><p>Recurring support covers each customer's tickets, and the KGraph keeps every fix quick to find and verify.</p></div>
    </div>
  </div>
</section>

<section>
  <div class="wrap">
    <p class="eyebrow">Start here</p>
    <h2 class="h2">Pick your path</h2>
    <div class="grid3">
      <a class="card" href="{{ '/use-robos/' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/desktop.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Use the apps</h3><p>Install RobOS, tour the suites, and turn on AI wherever you want it.</p><span class="go">Start using →</span></a>
      <a class="card" href="{{ '/build-apps/' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/wizard.svg" alt="" width="48" height="48" loading="lazy"></div><h3>Build apps</h3><p>Plan tasks, let an agent implement them, and review every branch before it becomes a pull request. Guides for solo developers and teams.</p><span class="go">Start building →</span></a>
      <a class="card" href="{{ '/robos-for-teams/' | relative_url }}"><div class="ic"><img class="ic-img" src="/assets/icons/building.svg" alt="" width="48" height="48" loading="lazy"></div><h3>RobOS for Teams</h3><p>Govern coding agents and roll RobOS out across your org.</p><span class="go">See why →</span></a>
    </div>
  </div>
</section>

<section class="final alt">
  <div class="wrap">
    <h2 class="h2">Replace one app today. Need less AI tomorrow.</h2>
    <div class="cta" style="margin-top:30px"><a class="btn btn-accent" href="{{ '/download/' | relative_url }}"><span class="btn-ic" style="--ic:url(/assets/icons/download.svg)" aria-hidden="true"></span> Download RobOS</a><a class="btn btn-ghost" href="https://github.com/nddipiazza/robos" target="_blank" rel="noopener"><span class="btn-ic" style="--ic:url(/assets/icons/star.svg)" aria-hidden="true"></span> Star on GitHub</a></div>
  </div>
</section>
