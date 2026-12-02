const { app, BrowserWindow, ipcMain, shell } = require('electron');
const path = require('path');
const fs = require('node:fs');
const { spawn, execSync } = require('child_process');
const { WindowsTools } = require('./windows-tools');
const windowsTools = process.platform === 'win32' ? new WindowsTools({
  root: process.env.ROBOS_APP_BASE ? path.dirname(process.env.ROBOS_APP_BASE) : undefined,
}) : null;

app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');
app.setName('robos-software-center');
app.setPath('userData', path.join(process.env.HOME || '/home/robos', '.config', 'robos', 'electron', 'software-center'));
if (!app.requestSingleInstanceLock()) { app.quit(); process.exit(0); }
app.on('second-instance', () => {
  const w = require('electron').BrowserWindow.getAllWindows()[0];
  if (w) { if (w.isMinimized()) w.restore(); w.focus(); }
});

let mainWindow = null;
const installLogs = {};

// Generates a robust install command for JetBrains snap IDEs.
// - Installs via snap --classic
// - Waits for snapd to write the desktop file
// - Copies or creates the .desktop file with correct Exec path (/snap/bin/<id>)
// - Refreshes GNOME's app database so the launcher appears immediately
function snapIdeInstallCmd(snapId, appName, wmClass) {
  const desktopSrc = `/var/lib/snapd/desktop/applications/${snapId}_${snapId}.desktop`;
  const desktopDst = `/usr/share/applications/${snapId}.desktop`;
  const iconPath = `/snap/${snapId}/current/bin/${snapId}.svg`;
  const fallbackDesktop = [
    '[Desktop Entry]', 'Version=1.0', 'Type=Application',
    `Name=${appName}`, `Exec=/snap/bin/${snapId} %f`, `Icon=${iconPath}`,
    'Categories=Development;IDE;', `StartupWMClass=${wmClass}`,
    'Terminal=false', 'StartupNotify=true',
  ].join('\\n');
  return [
    `sudo snap install ${snapId} --classic`,
    // Give snapd up to 10 s to write its desktop file
    `for i in $(seq 1 10); do [ -f "${desktopSrc}" ] && break; sleep 1; done`,
    // Copy snapd desktop file if present, otherwise write a minimal one
    `if [ -f "${desktopSrc}" ]; then sudo cp "${desktopSrc}" "${desktopDst}"; else printf "${fallbackDesktop}\\n" | sudo tee "${desktopDst}" > /dev/null; fi`,
    `sudo update-desktop-database /usr/share/applications/`,
  ].join(' && ');
}

// Tool registry — each tool has an install command and a check command
const TOOLS = [
  // ── AI ──
  {
    id: 'claude-cli',
    name: 'Claude CLI',
    description: 'Anthropic Claude Code — AI coding assistant',
    category: 'AI',
    source: 'npm (@anthropic-ai/claude-code)',
    checkCmd: 'which claude',
    installCmd: 'sudo npm install -g @anthropic-ai/claude-code',
    uninstallCmd: 'sudo npm uninstall -g @anthropic-ai/claude-code',
  },
  {
    id: 'github-copilot-cli',
    name: 'GitHub Copilot CLI',
    description: 'AI-powered CLI assistant from GitHub',
    category: 'AI',
    source: 'npm (@githubnext/github-copilot-cli)',
    checkCmd: 'npm list -g @githubnext/github-copilot-cli 2>/dev/null | grep copilot',
    installCmd: 'sudo npm install -g @githubnext/github-copilot-cli',
    uninstallCmd: 'sudo npm uninstall -g @githubnext/github-copilot-cli',
  },

  {
    id: 'openai-codex',
    name: 'OpenAI Codex CLI',
    description: 'OpenAI Codex — AI coding agent in your terminal',
    category: 'AI',
    source: 'npm (@openai/codex)',
    checkCmd: 'which codex',
    installCmd: 'sudo npm install -g @openai/codex && sudo apt-get install -y sqlite3',
    uninstallCmd: 'sudo npm uninstall -g @openai/codex',
  },
  {
    id: 'gemini-cli',
    name: 'Gemini CLI',
    description: 'Google Gemini CLI — the agent RobOS runs for the Antigravity / Gemini provider',
    category: 'AI',
    source: 'npm (@google/gemini-cli)',
    checkCmd: 'which gemini',
    installCmd: 'sudo npm install -g @google/gemini-cli',
    uninstallCmd: 'sudo npm uninstall -g @google/gemini-cli',
  },


  {
    id: 'vscode',
    name: 'VS Code',
    description: 'Visual Studio Code — lightweight code editor',
    category: 'IDE',
    source: 'code.visualstudio.com (deb package)',
    checkCmd: 'which code',
    installCmd: 'wget -qO /tmp/vscode.deb "https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64" && sudo dpkg -i /tmp/vscode.deb || sudo apt-get install -f -y && rm -f /tmp/vscode.deb && sudo cp /usr/share/applications/code.desktop /usr/share/applications/code.desktop.bak 2>/dev/null',
    uninstallCmd: 'sudo apt-get remove -y code && sudo rm -f /usr/share/applications/code.desktop',
  },
  {
    id: 'intellij-idea-community',
    name: 'IntelliJ IDEA Community',
    description: 'JetBrains Java/Kotlin IDE (free)',
    category: 'IDE',
    source: 'jetbrains.com (tar.gz)',
    checkCmd: 'ls /opt/idea-IC-*/bin/idea.sh 2>/dev/null | grep -q .',
    // Install via tarball so the IDE launches directly as Community Edition without a Trial/activation prompt.
    // The snap package triggers JetBrains' new licensing wizard even for the free tier.
    // JetBrains merged Community+Ultimate into a single tarball in 2025.x (code=IIC API now returns idea-IU).
    // Use the last version that ships a dedicated Community (idea-IC) tarball to avoid the Trial/activation prompt.
    installCmd: [
      'curl -L --retry 3 -o /tmp/ideaIC.tar.gz "https://download-cdn.jetbrains.com/idea/ideaIC-2024.3.tar.gz"',
      '&& sudo tar -xzf /tmp/ideaIC.tar.gz -C /opt',
      '&& IDEA_DIR=$(ls -d /opt/idea-IC-* | tail -1)',
      '&& sudo ln -sf "$IDEA_DIR/bin/idea.sh" /usr/local/bin/idea',
      '&& ICON="$IDEA_DIR/bin/idea.svg"',
      // Use echo+tee to avoid printf treating %f as a format specifier
      '&& { echo "[Desktop Entry]"; echo "Type=Application"; echo "Name=IntelliJ IDEA Community"; echo "Exec=idea %f"; echo "Icon=$ICON"; echo "Categories=Development;IDE;"; echo "StartupWMClass=jetbrains-idea-ce"; echo "Terminal=false"; } | sudo tee /usr/share/applications/intellij-idea-community.desktop > /dev/null',
      // Pre-seed config so first-run wizard (Trial nag) is suppressed
      '&& mkdir -p "$HOME/.config/JetBrains/IdeaIC2024.3/options"',
      '&& [ -f "$HOME/.config/JetBrains/IdeaIC2024.3/options/other.xml" ] || printf \'<?xml version="1.0" encoding="UTF-8"?>\\n<application>\\n  <component name="GeneralSettings"><option name="confirmExit" value="false" /></component>\\n  <component name="WelcomeScreen"><option name="showOnStartup" value="false" /></component>\\n</application>\\n\' > "$HOME/.config/JetBrains/IdeaIC2024.3/options/other.xml"',
      '&& rm -f /tmp/ideaIC.tar.gz',
    ].join(' '),
    uninstallCmd: 'sudo rm -rf /opt/idea-IC-* /usr/local/bin/idea /usr/share/applications/intellij-idea-community.desktop',
  },
  {
    id: 'pycharm-community',
    name: 'PyCharm Community',
    description: 'JetBrains Python IDE (free)',
    category: 'IDE',
    source: 'snap (pycharm-community)',
    checkCmd: 'ls /snap/pycharm-community/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('pycharm-community', 'PyCharm Community', 'jetbrains-pycharm-ce'),
    uninstallCmd: 'sudo snap remove pycharm-community && sudo rm -f /usr/share/applications/pycharm-community*.desktop && sudo update-desktop-database /usr/share/applications/',
  },
  {
    id: 'webstorm',
    name: 'WebStorm',
    description: 'JetBrains JavaScript/TypeScript IDE',
    category: 'IDE',
    source: 'snap (webstorm)',
    checkCmd: 'ls /snap/webstorm/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('webstorm', 'WebStorm', 'jetbrains-webstorm'),
    uninstallCmd: 'sudo snap remove webstorm && sudo rm -f /usr/share/applications/webstorm*.desktop && sudo update-desktop-database /usr/share/applications/',
  },
  {
    id: 'goland',
    name: 'GoLand',
    description: 'JetBrains Go IDE',
    category: 'IDE',
    source: 'snap (goland)',
    checkCmd: 'ls /snap/goland/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('goland', 'GoLand', 'jetbrains-goland'),
    uninstallCmd: 'sudo snap remove goland && sudo rm -f /usr/share/applications/goland*.desktop && sudo update-desktop-database /usr/share/applications/',
  },
  {
    id: 'clion',
    name: 'CLion',
    description: 'JetBrains C/C++ IDE',
    category: 'IDE',
    source: 'snap (clion)',
    checkCmd: 'ls /snap/clion/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('clion', 'CLion', 'jetbrains-clion'),
    uninstallCmd: 'sudo snap remove clion && sudo rm -f /usr/share/applications/clion*.desktop && sudo update-desktop-database /usr/share/applications/',
  },
  {
    id: 'rider',
    name: 'Rider',
    description: 'JetBrains .NET IDE',
    category: 'IDE',
    source: 'snap (rider)',
    checkCmd: 'ls /snap/rider/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('rider', 'Rider', 'jetbrains-rider'),
    uninstallCmd: 'sudo snap remove rider && sudo rm -f /usr/share/applications/rider*.desktop && sudo update-desktop-database /usr/share/applications/',
  },
  {
    id: 'rustrover',
    name: 'RustRover',
    description: 'JetBrains Rust IDE',
    category: 'IDE',
    source: 'snap (rustrover)',
    checkCmd: 'ls /snap/rustrover/current 2>/dev/null',
    installCmd: snapIdeInstallCmd('rustrover', 'RustRover', 'jetbrains-rustrover'),
    uninstallCmd: 'sudo snap remove rustrover && sudo rm -f /usr/share/applications/rustrover*.desktop && sudo update-desktop-database /usr/share/applications/',
  },

  // ── Browsers ──
  {
    id: 'firefox',
    name: 'Firefox',
    description: 'Mozilla Firefox web browser (pre-installed as snap)',
    category: 'Browser',
    source: 'snap (firefox)',
    checkCmd: 'snap list firefox 2>/dev/null | grep -q firefox || which firefox',
    installCmd: 'sudo snap install firefox',
    uninstallCmd: 'sudo snap remove firefox',
  },
  {
    id: 'chromium',
    name: 'Chromium',
    description: 'Open-source browser from the Chromium project',
    category: 'Browser',
    source: 'snap (chromium)',
    checkCmd: 'snap list chromium 2>/dev/null | grep -q chromium || which chromium-browser || which chromium',
    installCmd: 'sudo snap install chromium',
    uninstallCmd: 'sudo snap remove chromium',
  },
  {
    id: 'google-chrome',
    name: 'Google Chrome',
    description: 'Google Chrome browser — downloaded directly from Google',
    category: 'Browser',
    source: 'dl.google.com (deb package)',
    checkCmd: 'which google-chrome || which google-chrome-stable',
    installCmd: 'wget -qO /tmp/google-chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb && sudo dpkg -i /tmp/google-chrome.deb; sudo apt-get install -f -y; rm -f /tmp/google-chrome.deb',
    uninstallCmd: 'sudo apt-get remove -y google-chrome-stable',
  },
  {
    id: 'thunderbird',
    name: 'Mozilla Thunderbird',
    description: 'Open-source Calendar (CalDAV), Contacts (CardDAV), and Email client integrated with RobOS Google Calendar',
    category: 'Browser',
    source: 'mozilla.org / apt (thunderbird + RobOS Google Calendar CalDAV)',
    noSudo: true,
    checkCmd: '(test -x "$HOME/.local/bin/thunderbird" || test -x "$HOME/.local/opt/thunderbird/thunderbird" || which thunderbird || test -x /usr/bin/thunderbird || test -x /snap/bin/thunderbird) && (test -f "$HOME/.local/share/applications/thunderbird.desktop" || test -f /usr/share/applications/thunderbird.desktop || test -f /var/lib/snapd/desktop/applications/thunderbird_thunderbird.desktop)',
    installCmd: `node -e '
const path = require("node:path");
const tb = require(${JSON.stringify(path.resolve(__dirname, '..', 'robos-lib', 'thunderbird-google'))});
const nc = require(${JSON.stringify(path.resolve(__dirname, '..', 'google-calendar', 'lib', 'named-calendars'))});
(async () => {
  const res = await tb.installThunderbird({ onLog: (s) => process.stdout.write(s) });
  if (!res.ok) { console.error(res.error || "Install failed"); process.exit(1); }
  console.log("✓ Installed:", res.version, "at", res.binaryPath);
  const syncRes = await nc.syncNamedCalendarsToThunderbird();
  if (syncRes.ok) {
    console.log("✓ Synced Named Google Calendars to Thunderbird:", syncRes.calendarsSynced.map(c => c.name).join(", "));
  }
  tb.configureAllGoogleAccountsInThunderbird();
  console.log("✓ Configured Thunderbird profile for RobOS Google Calendar (CalDAV) & Contacts (CardDAV)");
})();
'`,
    uninstallCmd: 'rm -rf "$HOME/.local/opt/thunderbird" "$HOME/.local/bin/thunderbird" "$HOME/.local/share/applications/thunderbird.desktop" "$HOME/Desktop/thunderbird.desktop"; update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true',
  },

  // ── Dev Tools ──  (Software Center)
  {
    id: 'gh-cli',
    name: 'GitHub CLI',
    description: 'Official GitHub command-line tool',
    category: 'Dev',
    source: 'cli.github.com (apt)',
    checkCmd: 'which gh',
    installCmd: 'curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null && sudo apt-get update -qq && sudo apt-get install -y gh',
    uninstallCmd: 'sudo apt-get remove -y gh',
  },
  {
    id: 'gh-copilot',
    name: 'GitHub Copilot CLI',
    description: 'GitHub Copilot coding agent for the terminal',
    category: 'Dev',
    source: 'npm (@github/copilot)',
    checkCmd: 'which copilot || test -f /usr/bin/copilot',
    installCmd: 'sudo npm install -g @github/copilot',
    uninstallCmd: 'sudo npm uninstall -g @github/copilot',
    updateCmd: 'sudo npm install -g @github/copilot@latest',
  },
  {
    id: 'docker',
    name: 'Docker',
    description: 'Container runtime',
    category: 'Dev',
    source: 'get.docker.com',
    checkCmd: 'which docker',
    installCmd: 'curl -fsSL https://get.docker.com | sh && sudo usermod -aG docker robos',
    uninstallCmd: 'sudo apt-get remove -y docker-ce docker-ce-cli containerd.io',
  },
  {
    id: 'lazygit',
    name: 'Lazygit',
    description: 'Terminal UI for git commands',
    category: 'Dev',
    source: 'github.com/jesseduffield/lazygit',
    checkCmd: 'which lazygit',
    installCmd: 'LAZYGIT_VERSION=$(curl -s "https://api.github.com/repos/jesseduffield/lazygit/releases/latest" | grep \'"tag_name"\' | sed -E \'s/.*"v([^"]+)".*/\\1/\') && curl -Lo /tmp/lazygit.tar.gz "https://github.com/jesseduffield/lazygit/releases/latest/download/lazygit_${LAZYGIT_VERSION}_Linux_x86_64.tar.gz" && cd /tmp && tar xf lazygit.tar.gz lazygit && sudo install lazygit /usr/local/bin/',
    uninstallCmd: 'sudo rm -f /usr/local/bin/lazygit',
  },
  {
    id: 'transmission',
    name: 'Transmission',
    description: 'Fast, easy, and free BitTorrent client (transmission-gtk)',
    category: 'Dev',
    source: 'apt (transmission-gtk)',
    checkCmd: 'which transmission-gtk || which transmission-qt || which transmission-cli',
    installCmd: 'sudo apt-get update -qq && sudo apt-get install -y transmission-gtk',
    uninstallCmd: 'sudo apt-get remove -y transmission-gtk',
  },

  // ── Screen Capture ──
  {
    id: 'flameshot',
    name: 'Flameshot',
    description: 'Powerful screenshot tool with annotation and upload support',
    category: 'Media',
    source: 'apt (flameshot)',
    checkCmd: 'which flameshot',
    installCmd: 'sudo apt-get install -y flameshot',
    uninstallCmd: 'pgrep flameshot | xargs -r kill; sudo apt-get remove -y flameshot',
    postInstallCmd: 'mkdir -p ~/.config/autostart && SRC=$(find /usr/share/applications -name "*lameshot*" | head -1) && [ -n "$SRC" ] && cp "$SRC" ~/.config/autostart/$(basename "$SRC"); DISPLAY=:0 nohup flameshot >/dev/null 2>&1 &',
    postUninstallCmd: 'rm -f ~/.config/autostart/*lameshot*',
  },
  {
    id: 'kazam',
    name: 'Kazam',
    description: 'Simple screen recorder with audio support',
    category: 'Media',
    source: 'apt (kazam)',
    checkCmd: 'which kazam',
    installCmd: 'sudo apt-get install -y kazam',
    uninstallCmd: 'sudo apt-get remove -y kazam',
  },
  {
    id: 'vlc',
    name: 'VLC Media Player',
    description: 'Free and open source cross-platform multimedia player',
    category: 'Media',
    source: 'apt (vlc)',
    checkCmd: 'which vlc',
    installCmd: 'sudo apt-get install -y vlc',
    uninstallCmd: 'sudo apt-get remove -y vlc',
  },
  {
    id: 'shotcut',
    name: 'Shotcut',
    description: 'Free and open source video editor with multitrack editing, subtitles, and voiceover recording',
    category: 'Media',
    source: 'apt (shotcut)',
    checkCmd: 'which shotcut',
    installCmd: 'sudo apt-get install -y shotcut',
    uninstallCmd: 'sudo apt-get remove -y shotcut',
  },
  {
    id: 'openshot',
    name: 'OpenShot Video Editor',
    description: 'Free and open source video editor for trimming clips, adding titles, and mixing audio',
    category: 'Media',
    source: 'apt (openshot-qt)',
    checkCmd: 'which openshot-qt',
    installCmd: 'sudo apt-get install -y openshot-qt',
    uninstallCmd: 'sudo apt-get remove -y openshot-qt',
  },
  {
    id: 'davinci-resolve',
    name: 'DaVinci Resolve Free',
    description: 'Professional video editing, color grading, visual effects, and audio mixing',
    category: 'Media',
    source: 'Blackmagic Design',
    downloadUrl: 'https://www.blackmagicdesign.com/event/davinciresolvedownload',
  },

  // ── CLI Utilities ──
  {
    id: 'ripgrep',
    name: 'ripgrep',
    description: 'Fast recursive search tool',
    category: 'CLI',
    source: 'apt (ripgrep)',
    checkCmd: 'which rg',
    installCmd: 'sudo apt-get install -y ripgrep',
    uninstallCmd: 'sudo apt-get remove -y ripgrep',
  },
  {
    id: 'fd-find',
    name: 'fd',
    description: 'Fast file finder (alternative to find)',
    category: 'CLI',
    source: 'apt (fd-find)',
    checkCmd: 'which fdfind || which fd',
    installCmd: 'sudo apt-get install -y fd-find',
    uninstallCmd: 'sudo apt-get remove -y fd-find',
  },
  {
    id: 'bat',
    name: 'bat',
    description: 'Cat clone with syntax highlighting',
    category: 'CLI',
    source: 'apt (bat)',
    checkCmd: 'which batcat || which bat',
    installCmd: 'sudo apt-get install -y bat',
    uninstallCmd: 'sudo apt-get remove -y bat',
  },
  {
    id: 'jq',
    name: 'jq',
    description: 'Command-line JSON processor',
    category: 'CLI',
    source: 'apt (jq)',
    checkCmd: 'which jq',
    installCmd: 'sudo apt-get install -y jq',
    uninstallCmd: 'sudo apt-get remove -y jq',
  },
  {
    id: 'fzf',
    name: 'fzf',
    description: 'Fuzzy finder for the terminal',
    category: 'CLI',
    source: 'apt (fzf)',
    checkCmd: 'which fzf',
    installCmd: 'sudo apt-get install -y fzf',
    uninstallCmd: 'sudo apt-get remove -y fzf',
  },
  {
    id: 'htop',
    name: 'htop',
    description: 'Interactive process viewer',
    category: 'CLI',
    source: 'apt (htop)',
    checkCmd: 'which htop',
    installCmd: 'sudo apt-get install -y htop',
    uninstallCmd: 'sudo apt-get remove -y htop',
  },
  {
    id: 'sqlite3',
    name: 'SQLite3',
    description: 'Lightweight serverless SQL database engine and CLI',
    category: 'CLI',
    source: 'apt (sqlite3)',
    checkCmd: 'which sqlite3',
    installCmd: 'sudo apt-get install -y sqlite3',
    uninstallCmd: 'sudo apt-get remove -y sqlite3',
  },
];

function checkInstalled(tool) {
  try {
    execSync(tool.checkCmd, { stdio: 'pipe' });
    return true;
  } catch {
    return false;
  }
}

async function getToolsWithStatus(force = false) {
  const tools = windowsTools ? await windowsTools.status(TOOLS, force) : TOOLS.map(tool => ({
    ...tool,
    installed: !tool.downloadUrl && checkInstalled(tool),
    supported: !tool.downloadUrl,
  }));
  return tools.map(t => ({
    ...t,
    installing: !!installLogs[t.id]?.installing,
    action: installLogs[t.id]?.action,
  }));
}

// Builds a shell preamble that ensures sudo works non-interactively.
// Strategy:
//   1. Try sudo -n (NOPASSWD — works on the RobOS VM out of the box).
//   2. Fall back to a zenity password dialog so GUI users can authenticate
//      without needing a terminal.
// The temporary askpass helper opens the password dialog directly, so passwords
// are never written into shell source or stored on disk.
const SUDO_PREAMBLE = `
__ROBOS_ASKPASS=$(mktemp /tmp/robos-askpass.XXXXXX) || exit 1
__robos_cleanup() { rm -f "$__ROBOS_ASKPASS"; }
trap __robos_cleanup EXIT
cat > "$__ROBOS_ASKPASS" <<'ROBOS_ASKPASS'
#!/bin/sh
exec zenity --password --title="RobOS Software Center" --text="Administrator password required to install software."
ROBOS_ASKPASS
chmod 700 "$__ROBOS_ASKPASS"
export SUDO_ASKPASS="$__ROBOS_ASKPASS"
if ! sudo -n true 2>/dev/null && ! sudo -A true; then
  echo "Authentication failed or cancelled."
  exit 1
fi
`;

function makeSudoCmd(cmd) {
  // Replace bare `sudo` with `sudo -A` so it uses SUDO_ASKPASS set by the preamble.
  // Already-flagged forms like `sudo -n`, `sudo -S` are left as-is.
  const patched = cmd.replace(/\bsudo\b(?!\s+-)/g, 'sudo -A');
  return `${SUDO_PREAMBLE}\n${patched}`;
}

function runInstall(tool, action) {
  if (installLogs[tool.id]?.installing) throw new Error('This installer is already running.');
  const cmd = action === 'uninstall' ? tool.uninstallCmd : tool.installCmd;
  const src = tool.source ? ` from ${tool.source}` : '';
  const label = action === 'uninstall'
    ? `Uninstalling ${tool.name}...\n`
    : `Downloading and installing ${tool.name}${src}...\n\n`;
  installLogs[tool.id] = { installing: true, log: label, action };

  if (mainWindow && !mainWindow.isDestroyed()) {
    mainWindow.webContents.send('install-progress', {
      toolId: tool.id, text: label, done: false, action
    });
  }

  const fullCmd = tool.noSudo ? cmd : makeSudoCmd(cmd);
  const proc = spawn('bash', ['-c', fullCmd], { env: { ...process.env, DEBIAN_FRONTEND: 'noninteractive' } });
  proc.on('error', error => {
    installLogs[tool.id].log += `\n${error.message}\n`;
    installLogs[tool.id].installing = false;
    mainWindow?.webContents.send('install-progress', { toolId: tool.id, text: `${error.message}\n`, done: true, success: false, action });
  });

  proc.stdout.on('data', (data) => {
    const text = data.toString();
    installLogs[tool.id].log += text;
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('install-progress', {
        toolId: tool.id, text, done: false, action
      });
    }
  });

  proc.stderr.on('data', (data) => {
    const text = data.toString();
    installLogs[tool.id].log += text;
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('install-progress', {
        toolId: tool.id, text, done: false, action
      });
    }
  });

  proc.on('close', (code) => {
    installLogs[tool.id].installing = false;
    installLogs[tool.id].exitCode = code;
    if (mainWindow && !mainWindow.isDestroyed()) {
      mainWindow.webContents.send('install-progress', {
        toolId: tool.id,
        text: `\n${action === 'uninstall' ? 'Uninstall' : 'Install'} ${code === 0 ? 'completed successfully' : 'failed (exit ' + code + ')'}.\n`,
        done: true,
        success: code === 0,
        action
      });
    }
    if (code === 0) {
      const postCmd = action === 'uninstall' ? tool.postUninstallCmd : tool.postInstallCmd;
      if (postCmd) {
        spawn('bash', ['-c', makeSudoCmd(postCmd)], { env: { ...process.env, DEBIAN_FRONTEND: 'noninteractive' }, detached: true, stdio: 'ignore' }).unref();
      }
    }
  });
}

async function requestInstall(toolId, action) {
  const tool = (await getToolsWithStatus()).find(t => t.id === toolId);
  if (!tool) return { error: 'Unknown software package.' };
  if (tool.downloadUrl) return { error: 'Use the publisher download button for this software.' };
  if (tool.installing) return { error: 'This installer is already running.' };
  if (!windowsTools) { runInstall(tool, action); return { started: true }; }
  if (!tool.supported) return { error: tool.unavailableReason };
  if (windowsTools.busy) return { error: 'Another installer is running. Wait for it to finish, then retry.' };
  const state = installLogs[tool.id] = { installing: true, log: '', action };
  const emit = (text, extra = {}) => {
    state.log += text;
    if (mainWindow && !mainWindow.isDestroyed()) mainWindow.webContents.send('install-progress', { toolId, text, action, done: false, ...extra });
  };
  emit(`${action === 'install' ? 'Installing' : 'Uninstalling'} ${tool.name}…\n`);
  // Return immediately so the renderer remains usable while progress streams.
  windowsTools.perform(tool, action, emit).then(() => {
    state.installing = false;
    emit(`\n${action === 'install' ? 'Install' : 'Uninstall'} completed and verified.\n`, { done: true, success: true });
  }).catch(error => {
    state.installing = false;
    emit(`\n${error.message}\n`, { done: true, success: false });
  });
  return { started: true };
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 900,
    height: 650,
    backgroundColor: '#0d1117',
    icon: fs.existsSync(path.join(__dirname, 'icon.png')) ? path.join(__dirname, 'icon.png') : undefined,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      nodeIntegration: false
    }
  });

  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  mainWindow.on('closed', () => { mainWindow = null; });
}

app.whenReady().then(() => {
  ipcMain.handle('get-tools', (_e, force) => getToolsWithStatus(force === true));
  ipcMain.handle('install-tool', (_e, toolId) => requestInstall(toolId, 'install'));
  ipcMain.handle('uninstall-tool', (_e, toolId) => requestInstall(toolId, 'uninstall'));
  ipcMain.handle('open-tool-download', (_e, toolId) => {
    const url = TOOLS.find(tool => tool.id === toolId)?.downloadUrl;
    if (!url) throw new Error('No publisher download is available for this software.');
    return shell.openExternal(url);
  });
  ipcMain.handle('manage-windows-software', () => process.platform === 'win32' && shell.openExternal('ms-settings:appsfeatures'));
  ipcMain.handle('get-install-log', (_e, toolId) => {
    return installLogs[toolId]?.log || '';
  });

  createWindow();

  // Debug server (optional) — same resolution order as every other RobOS app.
  let _debug = null;
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'dom-snapshot'),
    path.resolve(__dirname, '..', 'robos-lib', 'dom-snapshot'),
    '/usr/local/share/robos/robos-lib/dom-snapshot',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { _debug = require(p); break; } catch {}
  }
  if (_debug) {
    try {
      _debug.registerSnapshotIPC(mainWindow);
      _debug.startDebugServer(mainWindow, 19137, 'software-center');
    } catch {}
  }
});

app.on('window-all-closed', () => app.quit());
