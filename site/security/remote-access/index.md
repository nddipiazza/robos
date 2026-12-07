---
layout: default
title: RobOS Remote Access
seo_title: "Secure app connectivity with RobOS Remote Access"
description: "How an outbound Cloudflare Tunnel, Google sign-in, and server-side invitations protect access to apps on your RobOS server."
permalink: /security/remote-access/
extra_css: /assets/remote-access-security.css
body_class: remote-access-security
og_image: /assets/security/remote-access.png
og_image_alt: "RobOS Remote Access showing a recipient’s app invitations and Google Drive permissions"
og_image_width: 1120
og_image_height: 660
schema_type: TechArticle
---
<div class="wrap security-layout">
  <nav class="security-nav" aria-label="On this page">
    <a href="#connectivity">Connectivity</a>
    <a href="#sign-in">Sign-in and authorization</a>
    <a href="#setup">Setup</a>
    <a href="#robos-server">RobOS server</a>
    <a href="#cloudflare-setup">Cloudflare</a>
    <a href="#google-setup">Google</a>
    <a href="#invite">Invite and verify</a>
  </nav>
  <div class="security-content">
    <header class="security-intro">
      <p><a href="{{ '/security/' | relative_url }}">Security</a> / Remote Access</p>
      <h1>RobOS Remote Access</h1>
      <p class="security-lead">Give someone a bookmarkable link to a web app on your RobOS server. Cloudflare carries the traffic, Google verifies the visitor’s email, and RobOS grants access to the invited account. Your server’s inbound ports can stay closed.</p>
    </header>
    <section id="connectivity" aria-labelledby="connectivity-heading">
      <h2 id="connectivity-heading">How traffic reaches your server</h2>
      <figure class="security-diagram">
        <figcaption>Browser request path</figcaption>
        <div class="security-network">
          <div class="network-node">
            <strong>Guest browser</strong>
            <span>Saved app URL</span>
          </div>
          <div class="network-arrow"><span>HTTPS</span><i aria-hidden="true"></i></div>
          <div class="network-node">
            <strong>Cloudflare edge</strong>
            <span>Published hostname or Worker</span>
          </div>
          <div class="network-arrow"><span>Encrypted tunnel</span><i aria-hidden="true"></i></div>
          <div class="network-server" role="group" aria-label="RobOS server boundary">
            <strong class="network-label">RobOS server</strong>
            <div class="network-server-path">
              <div class="network-node">
                <strong>cloudflared</strong>
                <span>Tunnel connector</span>
              </div>
              <div class="network-arrow" aria-label="Forwards to"><i aria-hidden="true"></i></div>
              <div class="network-node">
                <strong>Access gateway</strong>
                <code>127.0.0.1:19408</code>
              </div>
              <div class="network-arrow"><span>If allowed</span><i aria-hidden="true"></i></div>
              <div class="network-node">
                <strong>RobOS web app</strong>
                <span>Configured local port</span>
              </div>
            </div>
          </div>
        </div>
        <div class="tunnel-initiation">
          <div class="auth-exchange reverse"><strong>Cloudflare</strong><span><small>Outbound connection</small><i aria-hidden="true"></i></span><strong>cloudflared</strong></div>
          <p>Browser requests travel back through the connection the server initiated. Your router needs no inbound port forwarding.</p>
        </div>
      </figure>
      <dl class="security-boundaries">
        <div><dt>Public endpoint</dt><dd>Cloudflare accepts HTTPS for the registered hostname.</dd></div>
        <div><dt>App gateway</dt><dd>Only the gateway on <code>127.0.0.1:19408</code> receives tunneled requests.</dd></div>
        <div><dt>Admin interface</dt><dd><code>127.0.0.1:19407</code> stays off the public route. Admins connect locally or over an SSH forward.</dd></div>
      </dl>
      <p><a href="https://developers.cloudflare.com/tunnel/configuration/">Cloudflare Tunnel connection requirements</a></p>
    </section>
    <section id="sign-in" aria-labelledby="sign-in-heading">
      <h2 id="sign-in-heading">Who gets through</h2>
      <figure class="security-diagram">
        <figcaption>Google sign-in and the RobOS access check</figcaption>
        <ol class="auth-flow">
          <li>
            <div class="auth-exchange"><strong>Browser</strong><span><i aria-hidden="true"></i><small>Open app link</small></span><strong>RobOS</strong></div>
            <p>RobOS starts sign-in when the visitor selects <strong>Sign in with Google</strong>.</p>
          </li>
          <li>
            <div class="auth-exchange"><strong>Browser</strong><span><i aria-hidden="true"></i><small>Sign in</small></span><strong>Google</strong></div>
            <p>Google authenticates the visitor and returns an authorization code through the browser.</p>
          </li>
          <li>
            <div class="auth-exchange"><strong>Browser</strong><span><i aria-hidden="true"></i><small>Return code</small></span><strong>RobOS</strong></div>
            <p>The browser sends the code to the app’s <code>/.robos/access/callback</code> over the same tunnel.</p>
          </li>
          <li>
            <div class="auth-exchange"><strong>RobOS</strong><span><i aria-hidden="true"></i><small>Exchange code</small></span><strong>Google</strong></div>
            <p>RobOS verifies the signed ID token and checks the verified email against the invitation for this app. A match creates a signed session cookie. Otherwise, access is denied.</p>
          </li>
          <li>
            <div class="auth-exchange"><strong>Browser</strong><span><i aria-hidden="true"></i><small>Send session</small></span><strong>RobOS</strong></div>
            <p>The gateway checks the session and the current invitation on each request before forwarding to the app. Revoking the invitation ends access, including active streams and WebSockets.</p>
          </li>
        </ol>
      </figure>
      <p>Google sign-in uses <code>openid</code> and <code>email</code>. Sharing individual Google Drive documents uses a separate, optional connection.</p>
    </section>
    <section id="setup" aria-labelledby="setup-heading">
      <h2 id="setup-heading">Set up a public app link</h2>
      <div class="security-step" id="robos-server">
        <h3>1. Start the RobOS service</h3>
        <p>Start the web app you want to share. From the RobOS checkout on your Linux server, run the installer as the service owner.</p>
        <pre><code>bash packages/remote-access/install-server.sh
curl --fail http://127.0.0.1:19407/health</code></pre>
        <p>The installer starts a systemd user service. Run the Cloudflare connector on the same host.</p>
      </div>
      <div class="security-step" id="cloudflare-setup">
        <h3>2. Connect Cloudflare</h3>
        <p>Under <strong>Networking → Tunnels</strong>, create a named tunnel. Follow Cloudflare’s instructions to install <code>cloudflared</code> as a service on the RobOS server. Wait for the tunnel to report healthy and keep its connector token private.</p>
        <h4>Use your own Cloudflare domain</h4>
        <p>Under the tunnel’s <strong>Routes</strong>, add a <strong>Published application</strong> route for a hostname such as <code>shopping.example.com</code>. Set the Service URL to <code>http://127.0.0.1:19408</code> and leave the HTTP Host Header override empty so the gateway receives the public hostname.</p>
        <h4>Use a <code>workers.dev</code> hostname</h4>
        <ol>
          <li>In <strong>Workers VPC → Services</strong>, make an HTTP VPC Service through your named tunnel. Set the host to <code>127.0.0.1</code> and port to <code>19408</code>. The Worker uses this service through the tunnel directly.</li>
          <li>Create a Worker on the Free plan, use the RobOS Worker relay as its module code, and bind the VPC Service as <code>ROBOS_GATEWAY</code>.</li>
          <li>Set <code>ROBOS_PUBLIC_HOST</code> to the Worker’s exact hostname, without the URL scheme or a trailing slash. Deploy and use that hostname in Google and RobOS.</li>
        </ol>
        <p>Workers VPC is available on the Free plan during its open beta. Standard Workers limits apply.</p>
        <ul class="security-links">
          <li><a href="https://developers.cloudflare.com/tunnel/get-started/">Tunnel setup</a></li>
          <li><a href="https://developers.cloudflare.com/workers-vpc/get-started/">Workers VPC setup</a></li>
          <li><a href="https://developers.cloudflare.com/workers-vpc/platform/pricing/">VPC pricing</a></li>
          <li><a href="https://github.com/nddipiazza/robos/blob/main/packages/remote-access/workers-vpc/worker.mjs">Worker relay source</a></li>
        </ul>
      </div>
      <div class="security-step" id="google-setup">
        <h3>3. Configure Google sign-in</h3>
        <ol>
          <li>Open <strong>Google Auth Platform</strong> in a Google Cloud project. Fill in <strong>Branding</strong> and choose <strong>External</strong> in <strong>Audience</strong> for personal Gmail accounts or users outside your Google Workspace organization.</li>
          <li>Under <strong>Clients</strong>, create a <strong>Web application</strong>. Add <code>https://shopping.example.com/.robos/access/callback</code> under <strong>Authorized redirect URIs</strong>, using your app’s exact hostname. Add a redirect URI for every app hostname you register.</li>
          <li>In RobOS Remote Access, open <strong>Settings → Google sign-in for invitees</strong> and save the client ID and secret. The secret belongs on the RobOS server. Google’s test-user list requirement exempts these identity-only scopes.</li>
        </ol>
        <ul class="security-links">
          <li><a href="https://console.cloud.google.com/auth/clients">Google Auth Platform Clients</a></li>
          <li><a href="https://developers.google.com/identity/openid-connect/openid-connect">Google OpenID Connect</a></li>
          <li><a href="https://support.google.com/cloud/answer/15549945">Google audience and testing rules</a></li>
        </ul>
      </div>
      <div class="security-step" id="invite">
        <h3>4. Register, invite, and verify</h3>
        <ol>
          <li>In <strong>Web apps → Add or edit a web app</strong>, enter the public hostname and the web app’s local port. Select <strong>Google through RobOS</strong> and choose the app integration. For Shopping Lists, select <strong>Shopping Lists</strong> and use port <code>19225</code>.</li>
          <li>Under <strong>Create an app invitation</strong>, select the app and add the guest’s Google email. In <strong>Access → By resource</strong>, select the app and copy its link. The guest can save it as a browser bookmark.</li>
          <li>Test the link in a private browser window, preferably over cellular data. Verify an invited Google account can open it and an uninvited account is denied. Use <strong>Access → By recipient</strong> to review or revoke a grant.</li>
        </ol>
        <p>Remote Access grants entry to the app. Check what invited users can see and change inside any general web app before sharing it.</p>
        <ul class="security-links">
          <li><a href="{{ '/remote-access/' | relative_url }}">Remote Access app reference</a></li>
          <li><a href="https://github.com/nddipiazza/robos/tree/main/packages/remote-access#use-cloudflare-access">Use a Cloudflare Access policy</a></li>
        </ul>
      </div>
    </section>
    <section id="google-docs" aria-labelledby="google-docs-heading">
      <h2 id="google-docs-heading">Use a Google Doc as the app launcher</h2>
      <ol>
        <li>Set up the app hostname and invite each guest’s Google email in Remote Access.</li>
        <li>For Shopping Lists, sync to Google Drive after registering the hostname. The next sync updates the launch button at the top of the existing Grocery, Target, and Costco Docs. For other apps, link a button or a line of text in the Doc to the app’s HTTPS URL.</li>
        <li>Share the Doc with the intended viewers. A guest opens the Doc, taps the button, and uses <strong>Sign in with Google</strong> when prompted. RobOS checks that the signed-in email still has an app invitation.</li>
      </ol>
      <p>Replace old temporary or credential-bearing links before sharing a launcher Doc. To manage both grants in Remote Access, connect a Google Drive account in <strong>Settings</strong> and add or import the launcher Doc. Then use <strong>Access → By recipient</strong> to review both permissions.</p>
      <p><a href="{{ '/security/#google-docs-sign-in' | relative_url }}">See the original Shopping Lists example</a></p>
    </section>
    <details class="security-screenshot">
      <summary>See invitations in the Remote Access app</summary>
      <img src="{{ '/assets/security/remote-access.png' | relative_url }}" alt="Remote Access desktop app showing a Shopping Lists invitation and a separate Grocery document permission for an example user" width="1120" height="660" loading="lazy">
    </details>
    <aside class="security-related" aria-label="Other security guides">
      <a href="{{ '/security/vpn-sandbox/' | relative_url }}">VPN Sandbox kill-switch proof</a>
    </aside>
  </div>
</div>
