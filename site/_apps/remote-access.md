---
title: "RobOS Remote Access"
package: remote-access
category: security-vault
component_type: app
permalink: /remote-access/
redirect_from:
  - /apps/remote-access/
summary: "Manage persistent RobOS web app invitations and optional Google Drive sharing"
description: "Manage persistent RobOS web app invitations and optional Google Drive sharing"
icon: remote-access.svg
---

Share bookmarkable links to apps on your RobOS server. The server holds the invitations, Google verifies the visitor’s email, and Cloudflare Tunnel connects outbound so you can keep inbound ports closed.

[Set up Cloudflare, Google sign-in, and your first invitation]({{ '/security/remote-access/' | relative_url }})

## Source and integration

The component lives in [`packages/remote-access`](https://github.com/nddipiazza/robos/tree/main/packages/remote-access).

Its entry point is [`main.js`](https://github.com/nddipiazza/robos/tree/main/packages/remote-access/main.js).

See the [package README](https://github.com/nddipiazza/robos/tree/main/packages/remote-access/README.md) for setup and usage.

## Run from source

From `packages/remote-access`, install the dependencies and run:

```bash
npm install
npm start
```

## Validation

Run `npm test` from `packages/remote-access`. The command is defined in the [package manifest](https://github.com/nddipiazza/robos/tree/main/packages/remote-access/package.json).
