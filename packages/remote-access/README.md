# RobOS Remote Access

Remote Access manages persistent web app links and invitations on a RobOS server. A guest can save the HTTPS link in Chrome and reopen it whenever the server and tunnel are online. Each app uses its own hostname and Access application. You can separately grant or revoke view access to individual Google Drive files through a Google account signed in on the server.

## Set up the service

On the RobOS server, run `bash packages/remote-access/install-server.sh` as the RobOS service owner. This installs and enables the `robos-services-remote-access.service` user unit. The admin interface listens at `http://127.0.0.1:19407` and the browser gateway listens at `http://127.0.0.1:19408`. Neither listener accepts direct LAN or internet connections. Hosts where the service should start before login need systemd user lingering enabled.

Open **RobOS Remote Access** on the server or from a desktop with a saved RobOS Services SSH host. The desktop app uses the first saved SSH host when there is no local service. Set `ROBOS_REMOTE_ACCESS_HOST_ID` to select a different entry in `~/.config/robos/services/hosts.json`. You can also forward the admin port manually and open it in your browser.

```bash
ssh -N -L 127.0.0.1:19407:127.0.0.1:19407 robos@your-server
```

Service state lives in `~/.config/robos/remote-access/state.json`. Back up this directory as server data. The sibling Shopping Lists key is a local credential. Cloudflare connector credentials and Google OAuth credentials live with their respective integrations.

## Use Google sign-in without Cloudflare Access

1. Set up a [named Cloudflare Tunnel](https://developers.cloudflare.com/tunnel/get-started/) to the Remote Access gateway at `http://127.0.0.1:19408`. The connector runs outbound. With an active Cloudflare domain, publish an app hostname on the tunnel and preserve its Host header.
2. In [Google Auth Platform](https://console.cloud.google.com/auth/clients), create a **Web application** OAuth client for Remote Access. Set the consent audience to **External** for personal Google accounts. Google exempts basic identity scopes from its test-user list requirement. Add `https://YOUR-HOST/.robos/access/callback` as an authorized redirect URI for each hostname. Remote Access requests only the `openid` and `email` scopes.
3. In Remote Access, save the web client ID and secret in **Settings → Google sign-in for invitees**. The secret and the local session key are stored in a private file on the server. Google Drive settings use a separate connection.
4. Save the web app with **Google through RobOS** as its sign-in method. For Shopping Lists, select its dedicated integration and port `19225`. Create email invitations and copy the HTTPS link from the invitation row. Invited Gmail and Google Workspace accounts can sign in directly in Chrome.

RobOS checks Google’s signed identity token and requires a current invitation on every request. Revoke an invitation in RobOS to end its sessions and active connections. A signed-in browser can reuse its session for up to seven days, including across server restarts.

## Use the Workers hostname without moving DNS

If your Cloudflare account has no active domain, a free Workers deployment can provide the bookmark at its `workers.dev` hostname while the named tunnel still connects outbound. [Workers VPC](https://developers.cloudflare.com/workers-vpc/) is in beta and its pricing may change after beta.

1. Create a named tunnel from **Networking → Tunnels** and run its connector on the RobOS server with QUIC. The connector needs no public hostname route when used through Workers VPC.
2. In **Compute → VPC**, create an HTTP **VPC Service** scoped to `127.0.0.1` and HTTP port `19408` through that tunnel.
3. Create a Worker on the Free plan and bind that VPC Service as `ROBOS_GATEWAY`. Set the `ROBOS_PUBLIC_HOST` Worker variable to the exact `workers.dev` hostname and deploy [the relay](workers-vpc/worker.mjs). The relay forwards only that hostname to the fixed VPC service.
4. Use that exact HTTPS callback in the Google client, then configure the app as **Google through RobOS** and create its invitations.

## Use Cloudflare Access

1. In Cloudflare Zero Trust, create a named tunnel. Install the `cloudflared` connector on the same server as Remote Access, using Cloudflare’s service or token-file setup. Cloudflare needs a domain you control.
2. Create a self-hosted Access application for the app’s hostname. Enable a human sign-in method such as Google or an email code. The policy needs to admit the identities that can request access. If you use an email allowlist at Cloudflare, add those same people there. For an identity provider limited to your organization, allow that group at Cloudflare and manage the specific app invitations in RobOS. Keep authentication required.
3. Add the published hostname to the named tunnel. Point it to `http://127.0.0.1:19408` and leave the origin Host header unchanged. Use a separate Access audience tag for each app. Put only the browser gateway behind Cloudflare. The connector initiates outbound connections and requires no inbound firewall rule or router port forwarding.
4. In Remote Access, save the Access team domain in **Settings**, then save the hostname, local app port and Access audience tag in **Web apps**. Choose **Shopping Lists** for its dedicated integration. A generic web app keeps its own authorization and must be safe for the invited users to use.
5. Create an invitation by selecting a web app and a RobOS user or typing their email. Copy the permanent link and send it to them. They sign in using the invited email and bookmark the link. Revoking an invitation ends the app grant, including active streams and WebSockets. An alternate share created outside Remote Access has its own permissions.

[Cloudflare Tunnel](https://developers.cloudflare.com/tunnel/concepts/) · [Cloudflare Access setup](https://developers.cloudflare.com/cloudflare-one/access-controls/applications/http-apps/self-hosted-public-app/)

### Shopping Lists

Use the current Shopping Lists server from this checkout. The gateway and Shopping Lists both read the server-installed key, so restart Shopping Lists after the first Remote Access install. The shared view has the household shopping lists and editing controls. Drive settings, voice dictation and pairing endpoints stay in the owner's view. When the host is registered, the next Shopping Lists Drive sync writes the permanent, authenticated hostname into the existing Google Docs.

## Share a Google Drive document

Select a signed-in server account in **Settings**, add a specific Drive document and grant view access by email. Use **Import server documents** to add launcher documents found in server settings. Remote Access checks the Google account’s access to each imported file before granting a share. You can also paste a Google Docs or Drive file link directly. Google Drive sharing is optional and works independently of web app invitations.

Remote Access records the Drive permission it creates. Revoking that permission leaves independent or inherited access in place. If a Google Doc still contains a temporary tunnel or a credential-bearing link, replace it with the permanent link before you grant access. Shopping Lists handles the replacement during its Drive sync. For other existing launcher docs update the launch link before sharing.

## Review access

Open **Access → Who has access** to review invitations saved on the server and permissions Google Drive reports for registered documents. **By resource** shows the people and permissions for a selected app or document. **By recipient** shows every registered resource a selected person or group can access. Search by name, email, or hostname and narrow results to web apps or documents. You can copy a permanent link or start an invitation from the selected resource. The **Web apps** tab also lets you find and edit an app by name or hostname.

The desktop app refreshes invitations while it’s open and reconnects if its SSH connection drops. Use **Refresh** to check Google Drive again. When Drive is unavailable, saved RobOS records and previous results show their verification status. Use Google Drive to manage permissions created outside Remote Access.

## Check the service

```bash
systemctl --user status robos-services-remote-access.service
journalctl --user -u robos-services-remote-access.service -n 50
curl --fail http://127.0.0.1:19407/health
node --test packages/remote-access/test/*.test.cjs
```
