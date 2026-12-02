---
title: "RobOS Services"
package: robos-services
category: "core-desktop"
icon: robos-services.svg
summary: "Install and control RobOS servers on this computer or over SSH"
description: "Install and control RobOS servers on this computer or over SSH"
---

RobOS Services installs and manages the servers used by the app suite. Open it from GNOME Applications or the RobOS launcher. Select **This computer** or add a Linux host with **Add SSH host**. Use **Install server** to install the service suite and **Enable boot startup** for Linux user-service lingering.

The suite includes an authenticated gateway, grocery lists, home device/scene definitions, game library and saves, dedicated multiplayer hosting, and eLearning courses and progress. Data persists in `~/.config/robos/services/data/`. The management APIs listen on loopback. Remote administration uses SSH.

Select a service to start, stop, restart, enable or disable startup, or read recent logs. Startup settings and running status are separate. Existing `robos-*.service` units are discovered in user and system scopes. System-wide changes require suitable sudo privileges. Windows local hosting uses per-user Task Scheduler jobs at sign-in.

Use **App-owned listeners** or **All services & source inventory** to inspect existing app, Cast, TV, game-control, MCP, socket and debug servers. Source-audited entries do not imply a running process. Embedded listeners stay with their owning app. Linux also discovers listening TCP and Unix sockets in existing RobOS processes; apps loading the shared DOM snapshot library record active Node listeners and endpoints on every platform.

Home Services stores device, scene and automation definitions. Physical protocols require separately configured drivers. The game save and learning services provide shared storage APIs for integrated clients.

Install from a checkout with `bash packages/robos-services/install-server.sh`, then `bash packages/robos-services/install-desktop.sh` on the GNOME desktop. Agent workflows are available as `install-robos-services` and `manage-robos-services`.

## Dedicated game hosting

Select a Linux SSH host and open **Game rooms**. From a source checkout, **Install game server** installs the managed service and the Starfall Command runtime. Choose a game and difficulty, then select **Create room**. Give each player their own seat invite. For Starfall Command, players paste their invites into **F8 → Co-op → Join hosted room**. The mission starts when both seats are ready, and the headless server runs the simulation.

Game administration uses the existing SSH connection. Players connect directly to the game worker from the LAN or a shared VPN. The default worker pool uses **UDP 18196–18203** and allows four active rooms. Seat invites expire with the room. The game server stores room status and results without storing invite codes. A service restart ends active rooms and retains past results.

Create and inspect a Starfall Command room from the repository root.

```bash
node packages/robos-services/cli.cjs game-room install home-server
node packages/robos-services/cli.cjs game-room games home-server
node packages/robos-services/cli.cjs game-room create home-server easy
node packages/robos-services/cli.cjs game-room list home-server
```

The authenticated management API on loopback TCP **19406** exposes **GET /v1/games**, **GET or POST /v1/rooms**, and **GET or DELETE /v1/rooms/{id}**. An updated RobOS Services gateway exposes the same routes under **/game-server**. Room creation accepts a registered `game`, a reachable invite `host`, game-specific `settings`, and an optional `minutes` lease from 5 to 240. Only the creation response includes the seat invites.

Each trusted adapter defines its game ID, capacity, supported settings, and executable. The service allocates a port and passes the settings and seat tickets to the worker at launch. The worker authenticates players and emits lifecycle events for the room record. Starfall Command is the first adapter.

## Client API

Forward the remote gateway with `ssh -N -L 19400:127.0.0.1:19400 USER@HOST`. Include `Authorization: Bearer TOKEN` on all requests, including health checks. Retrieve the token locally through **Client connection details**; do not put it in URLs, source control or logs.

| Service prefix | Collections | Purpose |
| --- | --- | --- |
| `/grocery-lists` | `/lists`, `/lists/{id}/items` | Shared shopping lists and checked items |
| `/home-services` | `/devices`, `/scenes`, `/automations` | Device and automation definitions |
| `/games` | `/library`, `/saves`, `/sessions` | Game metadata, saves and sessions |
| `/game-server` | `/v1/games`, `/v1/rooms` | Dedicated multiplayer catalog, rooms and results |
| `/elearning` | `/courses`, `/progress` | Course definitions and learner progress |

`GET` reads a collection or an individual resource. `POST` creates a resource with a `name`; `PATCH /{id}` updates it and `DELETE /{id}` removes it. Grocery items accept `quantity` and boolean `checked`. Other resources accept application-specific JSON in `data`; progress records also require `learner`. IDs are generated by the service. Requests are limited to 1 MiB. `/health` checks each service; a stopped upstream returns HTTP 503 through the gateway.

The app and service node registration is prepared in `.robos/proposals/robos-services.json`. Applying it is pending repair of pre-existing aggregate/package disagreement and graph validation failures. The Services nodes validate independently; this change does not rewrite unrelated graph entities.
