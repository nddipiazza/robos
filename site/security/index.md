---
layout: default
title: RobOS Security
description: "Explore RobOS security tools for YubiKey-protected passwords, hardware authentication, remote app access, private networking, and AI prompts."
permalink: /security/
extra_css: /assets/security.css
body_class: security-overview
og_image: /assets/landing/tiles/security.jpg
og_image_alt: "RobOS security tools"
schema_type: CollectionPage
---
<div class="wrap security-hub">
  <header class="page-h">
    <h1>RobOS Security</h1>
    <p>RobOS keeps your credentials, devices, network traffic, and AI prompts under your control. Passwords unlock with a physical key, self-hosted apps are shared only with invited accounts, and sensitive data is encrypted or stripped before it leaves your machine.</p>
    <ul class="security-summary" aria-label="Security features at a glance">
      <li><a href="#keys-and-passwords"><strong>Hardware-key unlock</strong><span>Open your KeePassXC vault with a YubiKey or FIDO2 touch, with or without a master password.</span></a></li>
      <li><a href="#keys-and-passwords"><strong>Hardware-backed SSH and signing</strong><span>Create FIDO2 SSH keys, sign Git commits, and require a key touch for PAM approval.</span></a></li>
      <li><a href="#network-security"><strong>Invite-only remote access</strong><span>Share an app through an outbound tunnel; the gateway checks each Google sign-in against the invitation list.</span></a></li>
      <li><a href="#network-security"><strong>Per-app VPN kill switch</strong><span>Run selected apps in their own network namespace; the kernel blocks their traffic if OpenVPN stops.</span></a></li>
      <li><a href="#network-security"><strong>Mutual-TLS device mesh</strong><span>Connect your machines with certificate-pinned peers across networks.</span></a></li>
      <li><a href="#data-and-agents"><strong>Encrypted settings sync</strong><span>Credential fields are stripped and synced files are encrypted with your vault passphrase.</span></a></li>
      <li><a href="#data-and-agents"><strong>Prompt Security Guard</strong><span>Redact or block credentials, personal data, and prompt-injection patterns in AI flows.</span></a></li>
      <li><a href="#data-and-agents"><strong>Agent profiles and code review</strong><span>Run commands in a throwaway home directory, and tie review approvals to the commit under test.</span></a></li>
    </ul>
    <nav class="app-pills" aria-label="On this page">
      <a href="#keys-and-passwords">Passwords and hardware keys</a>
      <a href="#network-security">Network security</a>
      <a href="#data-and-agents">Data and AI</a>
      <a href="#google-docs-sign-in">Google Docs sign-in example</a>
    </nav>
  </header>

  <section class="security-section" id="keys-and-passwords" aria-labelledby="keys-heading">
    <h2 id="keys-heading">Passwords and hardware keys</h2>
    <div class="security-grid">
      <article class="card">
        <h3>Pass Manager</h3>
        <p>Keep passwords, API tokens, and notes in an encrypted KeePassXC vault. With a compatible YubiKey or FIDO2 key, choose touch unlock with a password fallback, touch-only unlock, or require both the key and your master password.</p>
        <a class="security-link" href="{{ '/pass-manager/' | relative_url }}">Set up a YubiKey-protected vault</a>
      </article>
      <article class="card">
        <h3>RobOS Hardware Keys</h3>
        <p>Inspect a security key, test physical touch, and manage FIDO2 PINs and passkeys. On Linux, create hardware-backed SSH keys, configure Git commit signing, or enroll a key for touch approval with PAM.</p>
        <a class="security-link" href="{{ '/physical-keys/' | relative_url }}">Configure and test a physical key</a>
      </article>
      <article class="card">
        <h3>Security Setup</h3>
        <p>Initialize GPG, the traditional Unix <code>pass</code> store, and an SSH key on Linux. Pass Unlock manages the local unlock session for the password store.</p>
        <div class="security-actions">
          <a class="security-link" href="{{ '/security-setup/' | relative_url }}">Set up desktop credentials</a>
          <a class="security-link" href="{{ '/pass-unlock/' | relative_url }}">Pass Unlock reference</a>
        </div>
      </article>
      <article class="card">
        <h3>Account sign-in</h3>
        <p>Git Login Manager checks GitHub CLI sign-in, SSH connectivity, and Git identity. Cloud Accounts manages connected accounts and offers browser sign-in and token checks for Google.</p>
        <div class="security-actions">
          <a class="security-link" href="{{ '/git-login-manager/' | relative_url }}">Git Login Manager</a>
          <a class="security-link" href="{{ '/cloud-accounts/' | relative_url }}">Cloud Accounts</a>
        </div>
      </article>
    </div>
  </section>

  <section class="security-section" id="network-security" aria-labelledby="network-heading">
    <h2 id="network-heading">Network security</h2>
    <div class="security-grid">
      <article class="card" id="zero-leak-vpn-app-sandbox">
        <h3>VPN Sandbox</h3>
        <p>Route selected Linux apps through OpenVPN in their own network namespace. In the live kill-switch test, the kernel blocked the sandbox’s HTTPS, TCP, and UDP probes after OpenVPN stopped.</p>
        <div class="security-actions">
          <a class="security-link" href="{{ '/vpn-sandbox/' | relative_url }}">VPN Sandbox app</a>
          <a class="security-link" href="{{ '/security/vpn-sandbox/' | relative_url }}">See the kill-switch test</a>
        </div>
      </article>
      <article class="card">
        <h3>VPN Servers</h3>
        <p>Manage encrypted VPN account credentials and OpenVPN profiles, then test the provider connection before launching an app in the sandbox.</p>
        <a class="security-link" href="{{ '/vpn-servers/' | relative_url }}">Manage VPN accounts and servers</a>
      </article>
      <article class="card">
        <h3>Private Networks and App Mesh</h3>
        <p>Connect your RobOS machines and app services across networks. The built-in mesh uses mutual TLS and checks each peer against its pinned certificate fingerprint.</p>
        <div class="security-actions">
          <a class="security-link" href="{{ '/p2p/' | relative_url }}">Connect your RobOS devices</a>
          <a class="security-link" href="{{ '/app-mesh/' | relative_url }}">App Mesh reference</a>
        </div>
      </article>
      <article class="card">
        <h3>Remote Access</h3>
        <p>Share a browser link to a self-hosted app without opening an inbound router port. The RobOS gateway checks app invitations, and the desktop app shows which recipients have access.</p>
        <a class="security-link" href="{{ '/security/remote-access/' | relative_url }}">Read the Cloudflare and Google sign-in guide</a>
      </article>
    </div>
  </section>

  <section class="security-section" id="data-and-agents" aria-labelledby="data-heading">
    <h2 id="data-heading">Data and AI</h2>
    <div class="security-grid">
      <article class="card">
        <h3>Config Sync</h3>
        <p>Sync app settings between machines. Recognized credential fields are stripped before upload, and a vault passphrase encrypts the synced files and manifest.</p>
        <a class="security-link" href="{{ '/config-management/#security' | relative_url }}">How Config Sync protects settings</a>
      </article>
      <article class="card">
        <h3>Prompt Security Guard</h3>
        <p>Scan prompts for credentials, personal data, and common prompt-injection patterns in supported AI flows. Choose whether to redact matches, block prompts with matches, or record findings in a local audit log.</p>
        <a class="security-link" href="{{ '/training/harness-and-security/prompt-security-guard/' | relative_url }}">Configure the guard and see where it runs</a>
      </article>
      <article class="card">
        <h3>Temporary agent profiles</h3>
        <p>Give a command a temporary home directory and environment, then remove that directory when the profile ends. Commands retain the privileges of the account that launched them.</p>
        <a class="security-link" href="{{ '/training/harness-and-security/agent-profiles/' | relative_url }}">See what a profile isolates</a>
      </article>
      <article class="card">
        <h3>Evidence-based code review</h3>
        <p>Review changes and test evidence together, with required steps and approvals tied to the commit under review.</p>
        <a class="security-link" href="{{ '/code-review/evidence-based/' | relative_url }}">Read the review and approval workflow</a>
      </article>
    </div>
  </section>

  <section class="security-section" id="google-docs-sign-in" aria-labelledby="google-docs-heading">
    <article class="card security-story">
      <div>
        <p class="eyebrow">RobOS Shopping Lists</p>
        <h2 id="google-docs-heading">A Google Doc became the front door to our app</h2>
        <p>We put an <strong>Open Grocery Interactive Add/Remove Form</strong> button at the top of a private shopping-list Doc. On a phone, family members could read the list in Google Docs, then tap the button to open the live app running on our home server.</p>
        <p><strong>In the first version,</strong> an outbound Cloudflare Quick Tunnel gave the app a temporary HTTPS address. Drive sharing controlled who could open the Doc. The button carried a secret link that RobOS exchanged for a browser session. Anyone who had that link could use it while the tunnel was running.</p>
        <p><strong>With Google single sign-on (SSO),</strong> the same button points to a stable address on a named tunnel. The gateway offers <strong>Sign in with Google</strong> and checks the verified email against the app’s invitation list. A forwarded link still asks for an invited account. Drive sharing and app invitations can be granted or revoked separately.</p>
        <div class="security-actions">
          <a class="btn btn-sm" href="{{ '/security/remote-access/#google-docs' | relative_url }}">Set up the Google Docs launcher</a>
          <a class="security-link" href="{{ '/blog/robos-shopping-lists-android-pwa-google-gated-voice-sync/' | relative_url }}">Read about the Quick Tunnel prototype</a>
        </div>
      </div>
      <figure class="security-preview">
        <a href="{{ '/assets/blog/shopping-lists/06-google-doc-timestamped-table.png' | relative_url }}">
          <img src="{{ '/assets/blog/shopping-lists/06-google-doc-timestamped-table.png' | relative_url }}" alt="Original Grocery Shopping List document with the Open Grocery Interactive Add/Remove Form link above the shopping list" width="980" height="860" loading="lazy">
        </a>
        <figcaption>The original Grocery Doc with the launch button above the list.</figcaption>
      </figure>
    </article>
  </section>
</div>
<script>
  // Keep bookmarks to sections of the old Security page working.
  const remoteAccessSections = ['#connectivity', '#sign-in', '#setup', '#robos-server', '#cloudflare-setup', '#google-setup', '#invite'];
  if (remoteAccessSections.includes(window.location.hash)) {
    window.location.replace('{{ '/security/remote-access/' | relative_url }}' + window.location.hash);
  }
</script>
