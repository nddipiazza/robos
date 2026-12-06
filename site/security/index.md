---
layout: default
title: RobOS Remote Access
description: "Share bookmarkable links to apps on your RobOS server with an outbound Cloudflare Tunnel, Google sign-in, and revocable invitations. No inbound ports or router forwarding required."
permalink: /security/
extra_css: /assets/blog.css
og_image: /assets/security/remote-access.png
og_image_alt: "RobOS Remote Access showing one recipient’s app invitations and Google Drive permissions"
og_image_width: 1120
og_image_height: 660
schema_type: TechArticle
---
<section class="blog-hero">
  <div class="wrap">
    <p class="eyebrow">RobOS Security</p>
    <h1>RobOS Remote Access</h1>
    <p class="lead">Give someone a permanent link to an app on your RobOS server. They sign in with Google and can bookmark it in their browser. Your server connects out through Cloudflare Tunnel, so you can keep inbound ports closed.</p>
  </div>
  <nav class="blog-jump" aria-label="Remote Access setup">
    <a href="#robos-server">RobOS Server</a>
    <a href="#cloudflare-setup">Cloudflare setup</a>
    <a href="#google-setup">Google setup</a>
    <a href="#invite">Invite and verify</a>
  </nav>
</section>

<div class="blog-feed">
  <article class="blog-entry" aria-labelledby="remote-access-overview">
    <h2 id="remote-access-overview">Share an app and manage who can open it</h2>
    <p class="blog-summary">Cloudflare carries requests to your server over an outbound tunnel. Google verifies the visitor’s email. RobOS checks that email against the server’s invitation list for the specific app on every request.</p>
    <figure class="blog-fig documentary">
      <img src="{{ '/assets/security/remote-access.png' | relative_url }}" alt="The Remote Access desktop app in By recipient view, showing a Shopping Lists invitation and a separate Grocery document permission" width="1120" height="660" fetchpriority="high">
      <figcaption>Use <strong>By resource</strong> to see who has access to a specific app, or <strong>By recipient</strong> to see everything shared with a person. This example uses sample accounts.</figcaption>
    </figure>
    <div class="blog-body">
      <p>For example, invite a family member to Shopping Lists. They open the HTTPS link in Chrome, choose the Google account you invited, and bookmark the link. You can revoke their invitation from RobOS Remote Access. Revocation takes effect for existing sessions as well.</p>
      <p>Google sign-in uses identity and email only. Sharing a Google Drive document is optional and uses a separate connection. A direct permission on a Grocery Doc is managed independently of an invitation to the Shopping Lists app.</p>
    </div>
  </article>

  <article class="blog-entry" id="robos-server">
    <h2>1. Start Remote Access on your RobOS server</h2>
    <div class="blog-body">
      <p>Start the web app you want to share. On the Linux RobOS server, run the Remote Access installer from the RobOS checkout as the service owner.</p>
      <pre class="blog-log">bash packages/remote-access/install-server.sh
curl --fail http://127.0.0.1:19407/health</pre>
      <p>Remote Access runs as a systemd user service. Port <code>19407</code> is for administration over loopback or an SSH forward. Cloudflare should reach only the browser gateway on <code>127.0.0.1:19408</code>. Run <code>cloudflared</code> on the same host and leave inbound router and firewall rules closed.</p>
    </div>
    <div class="blog-links">
      <a href="{{ '/remote-access/' | relative_url }}">Remote Access app reference</a>
      <a href="https://developers.cloudflare.com/tunnel/configuration/">Cloudflare Tunnel connection requirements</a>
    </div>
  </article>

  <article class="blog-entry" id="cloudflare-setup">
    <h2>2. Connect Cloudflare</h2>
    <div class="blog-body">
      <ol>
        <li>In the Cloudflare dashboard, open <strong>Networking → Tunnels</strong> and create a named tunnel. Choose your server’s operating system and follow Cloudflare’s connector installation instructions. Run the connector as a service and wait for the tunnel to show as healthy. Keep its token private.</li>
        <li>Choose the permanent hostname you’ll share. Use a hostname on a Cloudflare-managed domain you own, or use a <code>workers.dev</code> hostname for personal sharing without a custom domain.</li>
      </ol>
      <h3>Use a domain you own</h3>
      <p>On the tunnel’s <strong>Routes</strong> page, add a <strong>Published application</strong> route for a hostname such as <code>shopping.example.com</code>. Set the Service URL to <code>http://127.0.0.1:19408</code> and leave the HTTP Host Header override empty so RobOS receives the public hostname.</p>
      <h3>Use a Workers hostname</h3>
      <ol>
        <li>In <strong>Workers VPC → Services</strong>, create an HTTP VPC Service through your named tunnel. Set the host to <code>127.0.0.1</code> and the HTTP port to <code>19408</code>. This route uses the VPC Service as its origin. Leave the tunnel’s published application routes empty if this is the only app using it.</li>
        <li>In <strong>Workers &amp; Pages</strong>, create a Worker on the Free plan for the app. Use the RobOS Worker relay as its module code. Add a <strong>VPC Service</strong> binding named <code>ROBOS_GATEWAY</code> and select the service you just created.</li>
        <li>Set the Worker’s <code>ROBOS_PUBLIC_HOST</code> variable to its exact <code>workers.dev</code> hostname, without <code>https://</code> or a trailing slash. Deploy the Worker and use that hostname in the Google and RobOS steps below.</li>
      </ol>
      <p>Workers VPC is available on the Free plan during its open beta. Standard Workers limits apply.</p>
    </div>
    <div class="blog-links">
      <a href="https://developers.cloudflare.com/tunnel/get-started/">Cloudflare Tunnel setup</a>
      <a href="https://developers.cloudflare.com/workers-vpc/get-started/">Workers VPC setup</a>
      <a href="https://developers.cloudflare.com/workers-vpc/platform/pricing/">Workers VPC pricing</a>
      <a href="https://github.com/nddipiazza/robos/blob/main/packages/remote-access/workers-vpc/worker.mjs">RobOS Worker relay source</a>
    </div>
  </article>

  <article class="blog-entry" id="google-setup">
    <h2>3. Configure Google sign-in</h2>
    <div class="blog-body">
      <ol>
        <li>In <strong>Google Auth Platform</strong>, create or select a Google Cloud project. Under <strong>Branding</strong>, set the app name and support contact. Under <strong>Audience</strong>, choose <strong>External</strong> to invite personal Gmail accounts or users outside your Google Workspace organization.</li>
        <li>Under <strong>Clients</strong>, create an OAuth client of type <strong>Web application</strong>. Add <code>https://shopping.example.com/.robos/access/callback</code> under <strong>Authorized redirect URIs</strong>, replacing <code>shopping.example.com</code> with the exact hostname from step 2. Add one redirect URI for each RobOS app hostname. The scheme, host, and path must match.</li>
        <li>In the RobOS Remote Access desktop app, open <strong>Settings → Google sign-in for invitees</strong>. Enter the Google web client ID and client secret, then select <strong>Save Google sign-in</strong>. Store the client secret here on your server and keep it out of the Worker and any shared documents.</li>
      </ol>
      <p>RobOS requests only <code>openid</code> and <code>email</code>. Google exempts those sign-in scopes from its External Testing user-list requirement. Invitations are managed in RobOS.</p>
    </div>
    <div class="blog-links">
      <a href="https://console.cloud.google.com/auth/clients">Google Auth Platform Clients</a>
      <a href="https://developers.google.com/identity/openid-connect/openid-connect">Google OpenID Connect setup</a>
      <a href="https://support.google.com/cloud/answer/15549945">Google audience and testing rules</a>
    </div>
  </article>

  <article class="blog-entry" id="invite">
    <h2>4. Register the app, invite someone, and test the link</h2>
    <div class="blog-body">
      <ol>
        <li>In <strong>Web apps → Add or edit a web app</strong>, enter the app name, public hostname, and the app’s local port. Select <strong>Google through RobOS</strong> and the appropriate integration, then save. For Shopping Lists, select the <strong>Shopping Lists</strong> integration and use port <code>19225</code>.</li>
        <li>Under <strong>Create an app invitation</strong>, select the app and enter the recipient’s Gmail or Google Workspace address. In <strong>Access → By resource</strong>, select the app and choose <strong>Copy link</strong>. Send the link to the recipient to bookmark.</li>
        <li>Open the link in a private browser window, ideally on a phone using cellular data. Check that it prompts for Google sign-in, the invited account opens the app, and an account without an invitation is denied. Use <strong>Access → By recipient</strong> to review or revoke an invitation.</li>
      </ol>
      <p>Before sharing a general web app, verify what an invited person can see and change inside it. Remote Access grants entry to the app. The app controls its own internal roles and permissions.</p>
    </div>
    <div class="blog-links">
      <a href="{{ '/remote-access/' | relative_url }}">Remote Access app reference</a>
      <a href="https://github.com/nddipiazza/robos/tree/main/packages/remote-access#use-cloudflare-access">Use a Cloudflare Access policy</a>
    </div>
  </article>

  <aside class="blog-links" id="zero-leak-vpn-app-sandbox" aria-label="Other security guides">
    <a href="{{ '/security/vpn-sandbox/' | relative_url }}">Read the VPN Sandbox kill-switch proof</a>
  </aside>
</div>
