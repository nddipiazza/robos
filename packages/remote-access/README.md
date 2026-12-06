# RobOS Remote Access

Remote Access manages persistent web app links and invitations on a RobOS server. A guest can save the HTTPS link in Chrome and reopen it whenever the server and tunnel are online. Each app uses its own hostname and Access application. You can separately grant or revoke view access to individual Google Drive files through a Google account signed in on the server.

## Set up the service

On the RobOS server, run `bash packages/remote-access/install-server.sh` as the RobOS service owner. This installs and enables the `robos-services-remote-access.service` user unit. The admin interface listens at `http://127.0.0.1:19407` and the browser gateway listens at `http://127.0.0.1:19408`. Neither listener accepts direct LAN or internet connections. Hosts where the service should start before login need systemd user lingering enabled.

Open **RobOS Remote Access** on the server or from a desktop with a saved RobOS Services SSH host. The desktop app uses the first saved SSH host when there is no local service. Set `ROBOS_REMOTE_ACCESS_HOST_ID` to select a different entry in `~/.config/robos/services/hosts.json`. You can also forward the admin port manually and open it in your browser.

```bash
ssh -N -L 127.0.0.1:19407:127.0.0.1:19407 robos@your-server
```

Service state lives in `~/.config/robos/remote-access/state.json`. Back up this directory as server data. The sibling Shopping Lists key is a local credential. Cloudflare connector credentials and Google OAuth credentials live with their respective integrations.

## Publish a web app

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

## Check the service

```bash
systemctl --user status robos-services-remote-access.service
journalctl --user -u robos-services-remote-access.service -n 50
curl --fail http://127.0.0.1:19407/health
node --test packages/remote-access/test/*.test.cjs
```
