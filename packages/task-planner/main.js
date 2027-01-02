'use strict';
const { app, BrowserWindow, ipcMain, shell, dialog } = require('electron');
const path  = require('path');
const fs    = require('fs');
const os    = require('os');
const cp    = require('child_process');
const https = require('https');
const { execSync } = require('child_process');

app.commandLine.appendSwitch('no-sandbox');
app.commandLine.appendSwitch('disable-gpu');
app.commandLine.appendSwitch('disable-dev-shm-usage');

const SETTINGS_FILE   = path.join(os.homedir(), '.config', 'robos', 'settings.json');
const PROJECTS_DIR    = path.join(os.homedir(), '.config', 'robos', 'task-planner', 'projects');
require('./lib/project-plan').registerPlanIPC(ipcMain, () => {
  if (!process.env.ROBOS_GRAPH_ROOT) throw new Error('Set ROBOS_GRAPH_ROOT to the project graph workspace');
  return process.env.ROBOS_GRAPH_ROOT;
});

const { TemplateManager } = require('./lib/template-manager');
const templateManager = new TemplateManager();

function ensureProjectsDir() {
  fs.mkdirSync(PROJECTS_DIR, { recursive: true });
}

function projectFile(id) {
  return path.join(PROJECTS_DIR, `${id}.json`);
}

function listProjectFiles() {
  ensureProjectsDir();
  return fs.readdirSync(PROJECTS_DIR)
    .filter(f => f.endsWith('.json'))
    .map(f => {
      try { return JSON.parse(fs.readFileSync(path.join(PROJECTS_DIR, f), 'utf8')); }
      catch { return null; }
    })
    .filter(Boolean)
    .sort((a, b) => (b.updatedAt || 0) - (a.updatedAt || 0));
}

// ── robos-lib: agent-personas ────────────────────────────────────────────────
let agentPersonasLib = null;
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'agent-personas'),
    path.resolve(__dirname, '..', 'robos-lib', 'agent-personas'),
    '/usr/local/share/robos/robos-lib/agent-personas',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { agentPersonasLib = require(p); break; } catch {}
  }
} catch {}

// ── robos-lib: ai-json ────────────────────────────────────────────────────────
let aiJson = null;
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'ai-json'),
    path.resolve(__dirname, '..', 'robos-lib', 'ai-json'),
    '/usr/local/share/robos/robos-lib/ai-json',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { aiJson = require(p); break; } catch {}
  }
} catch {}

const JSON_RULES_PROMPT = aiJson ? aiJson.JSON_RULES_PROMPT : `CRITICAL JSON RULES: Return ONLY a JSON array. No markdown, no prose, no code fences.`;

// ── Debug server ──────────────────────────────────────────────────────────────
let _debugServer = null;
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'dom-snapshot'),
    path.resolve(__dirname, '..', 'robos-lib', 'dom-snapshot'),
    '/usr/local/share/robos/robos-lib/dom-snapshot',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { _debugServer = require(p); break; } catch {}
  }
} catch {}

// ── Logger ────────────────────────────────────────────────────────────────────
let log = { info: () => {}, warn: () => {}, error: () => {}, debug: () => {} };
try {
  const libPaths = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'logger'),
    path.resolve(__dirname, '..', 'robos-lib', 'logger'),
    '/usr/local/share/robos/robos-lib/logger',
  ].filter(Boolean);
  for (const p of libPaths) {
    try { const m = require(p); log = m.createLogger('task-planner'); m.registerLogsIPC && m.registerLogsIPC(ipcMain); break; } catch {}
  }
} catch {}

// ── Settings ──────────────────────────────────────────────────────────────────
function readSettings() {
  try { return JSON.parse(fs.readFileSync(SETTINGS_FILE, 'utf8')); }
  catch { return {}; }
}

function getActiveServer(settings) {
  if (process.env.ROBOS_GRAPH_ROOT) {
    const {GraphWorkspace}=require('../robos-graph/lib/graph-workspace');
    const servers=new GraphWorkspace(process.env.ROBOS_GRAPH_ROOT).read()['robos:nodes'].filter(n=>[].concat(n['@type']||[]).includes('robos:TaskServer')&&n['robos:serverType']==='github');
    if(servers.length!==1)return null;
    const node=servers[0],repo=node['robos:projectKey'];
    if(!/^[\w.-]+\/[\w.-]+$/.test(repo||''))return null;
    const [gh_org,gh_repo]=repo.split('/');
    return {id:node['@id'],name:node['dcterms:title'],type:'github',gh_org,gh_repo,issue_types:[]};
  }
  const s = settings || readSettings();
  const servers = s.task_servers || [];
  if (!servers.length) {
    if (process.env.ROBOS_DEMO_SHOW === '1') {
      return {
        id: 'gitea-local',
        name: 'Gitea (Local OSS Forge)',
        type: 'gitea',
        url: 'http://127.0.0.1:3000',
        repo: 'robos/acme-petshop',
      };
    }
    return null;
  }
  const activeId = s.active_task_server;
  return servers.find(ts => ts.id === activeId) || servers[0];
}

// ── App window ────────────────────────────────────────────────────────────────
let mainWindow;
let projectsWatcher = null;

function startProjectsWatcher() {
  ensureProjectsDir();
  try {
    if (projectsWatcher) return;
    let debounceTimer = null;
    projectsWatcher = fs.watch(PROJECTS_DIR, (eventType, filename) => {
      if (debounceTimer) clearTimeout(debounceTimer);
      debounceTimer = setTimeout(() => {
        if (mainWindow && !mainWindow.isDestroyed()) {
          mainWindow.webContents.send('project-files-changed', { filename, eventType });
        }
      }, 100);
    });
  } catch (err) {
    console.warn('[task-planner] Could not watch projects directory:', err.message);
  }
}

function createWindow() {
  const iconPng = path.join(__dirname, 'icon.png');
  mainWindow = new BrowserWindow({
    width: 1100, height: 780,
    minWidth: 700, minHeight: 500,
    backgroundColor: '#0d1117',
    icon: fs.existsSync(iconPng) ? iconPng : undefined,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
    },
    title: 'RobOS Task Explorer',
    autoHideMenuBar: true,
  });
  mainWindow.loadFile(path.join(__dirname, 'renderer', 'index.html'));
  startProjectsWatcher();
  if (_debugServer) {
    _debugServer.registerSnapshotIPC && _debugServer.registerSnapshotIPC(mainWindow);
    _debugServer.startDebugServer(mainWindow, 19134, 'task-planner');
  }
}

app.setName('robos-task-planner');
app.setPath('userData', path.join(os.homedir(), '.config', 'robos', 'electron', 'task-planner'));
if (process.env.ROBOS_TEST !== '1' && process.env.ROBOS_TEST_MODE !== '1') {
  if (!app.requestSingleInstanceLock()) { app.quit(); process.exit(0); }
}
app.on('second-instance', () => {
  if (mainWindow) { if (mainWindow.isMinimized()) mainWindow.restore(); mainWindow.focus(); }
});
app.whenReady().then(createWindow);
app.on('window-all-closed', () => app.quit());

// ── IPC ───────────────────────────────────────────────────────────────────────

// ── Helpers ───────────────────────────────────────────────────────────────────

function readPassSecret(passPath) {
  if (!passPath) return null;
  // Try standard pass command first
  try {
    const val = execSync(
      `bash -lc "pass ${passPath} 2>/dev/null | head -1"`,
      { timeout: 5000 }
    ).toString().trim();
    if (val) return val;
  } catch { /* fall through */ }
  // Fallback: decrypt .gpg file directly (handles no-TTY environments and plain-text seeded stores)
  try {
    const passDir = execSync(
      'bash -lc "echo ${PASSWORD_STORE_DIR:-$HOME/.password-store}"',
      { timeout: 2000 }
    ).toString().trim();
    const filePath = path.join(passDir, passPath + '.gpg');
    if (!fs.existsSync(filePath)) return null;
    // Try GPG decrypt (works for keyring-cached keys with loopback pinentry)
    try {
      const val = execSync(
        `gpg --batch --no-tty --quiet --pinentry-mode loopback --passphrase "" --decrypt "${filePath}" 2>/dev/null | head -1`,
        { timeout: 8000 }
      ).toString().trim();
      if (val) return val;
    } catch { /* ignore */ }
    // Last resort: if file is plain-text (dev/cloud-init seeded stores)
    const raw = fs.readFileSync(filePath, 'utf8').trim();
    if (raw && !raw.startsWith('\x85') && !raw.startsWith('\x99') && !/[\x00-\x08]/.test(raw)) {
      return raw.split('\n')[0].trim() || null;
    }
  } catch { /* ignore */ }
  return null;
}

async function jiraRequest(method, baseUrl, username, token, apiPath, body) {
  const urlStr = `${baseUrl.replace(/\/$/, '')}${apiPath}`;
  const parsed = new URL(urlStr);
  const auth   = Buffer.from(`${username}:${token}`).toString('base64');
  const bodyStr = body ? JSON.stringify(body) : null;

  return new Promise((resolve, reject) => {
    const options = {
      hostname: parsed.hostname,
      port: parsed.port || 443,
      path: parsed.pathname + (parsed.search || ''),
      method,
      headers: {
        'Authorization': `Basic ${auth}`,
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        ...(bodyStr ? { 'Content-Length': Buffer.byteLength(bodyStr) } : {}),
      },
      timeout: 20000,
    };

    const req = https.request(options, (res) => {
      let data = '';
      res.on('data', chunk => { data += chunk; });
      res.on('end', () => {
        if (res.statusCode >= 400) {
          // Safe error — no credentials in message
          return reject(new Error(`Jira returned HTTP ${res.statusCode} for ${method} ${apiPath}`));
        }
        try {
          resolve(data ? JSON.parse(data) : null);
        } catch {
          reject(new Error(`Jira response parse error for ${method} ${apiPath}`));
        }
      });
    });

    req.on('error', (e) => reject(new Error(`Jira request failed: ${e.message}`)));
    req.on('timeout', () => { req.destroy(); reject(new Error('Jira request timed out')); });

    if (bodyStr) req.write(bodyStr);
    req.end();
  });
}

// ── IPC ───────────────────────────────────────────────────────────────────────

ipcMain.handle('read-settings', () => readSettings());

ipcMain.handle('get-server-info', () => {
  const settings = readSettings();
  const server = getActiveServer(settings);
  if (!server) return { ok: false, error: 'No task server configured. Open RobOS Task Servers to add one.' };
  const jiraProject = server.jira_project || (server.projects && server.projects[0]) || '';
  return {
    ok: true,
    server: {
      id: server.id,
      type: server.type,
      name: server.name,
      issueTypes: server.issue_types || [],
      repo: server.type === 'github' ? `${server.gh_org || ''}/${server.gh_repo || ''}` : null,
      jiraUrl: server.type === 'jira' ? server.url : null,
      jiraProject: server.type === 'jira' ? jiraProject : null,
      jiraUsername: server.type === 'jira' ? (server.username || '') : null,
      jiraTokenPassPath: server.type === 'jira' ? (server.token_pass_path || '') : null,
    },
  };
});

ipcMain.handle('fetch-jira-epics', async (_, { jiraUrl, jiraProject, username, tokenPassPath }) => {
  try {
    const token = readPassSecret(tokenPassPath);
    if (!token) return { ok: false, error: 'Could not load Jira API token.' };
    const jql = encodeURIComponent(`project=${jiraProject} AND issuetype=Epic ORDER BY created DESC`);
    // Try v3 first; fall back to v2 if needed
    let data;
    try {
      data = await jiraRequest('GET', jiraUrl, username, token,
        `/rest/api/3/issue/search?jql=${jql}&fields=summary,key,status&maxResults=50`);
    } catch {
      data = await jiraRequest('GET', jiraUrl, username, token,
        `/rest/api/2/search?jql=${jql}&fields=summary,key,status&maxResults=50`);
    }
    const epics = (data && data.issues || []).map(issue => ({
      key: issue.key,
      summary: (issue.fields.summary || ''),
      status: issue.fields.status && issue.fields.status.name,
    }));
    return { ok: true, epics };
  } catch (e) {
    // Non-fatal — return empty epic list so UI stays usable
    return { ok: true, epics: [], warning: e.message };
  }
});

ipcMain.handle('list-agent-personas', () => {
  if (agentPersonasLib) {
    return { ok: true, personas: agentPersonasLib.loadAgentPersonas() };
  }
  return { ok: false, error: 'agent-personas library not available' };
});

ipcMain.handle('save-agent-persona', (_, persona) => {
  if (agentPersonasLib) {
    try {
      const saved = agentPersonasLib.saveAgentPersona(persona);
      return { ok: true, persona: saved };
    } catch (e) {
      return { ok: false, error: e.message };
    }
  }
  return { ok: false, error: 'agent-personas library not available' };
});

ipcMain.handle('reset-agent-personas', () => {
  if (agentPersonasLib) {
    return { ok: true, personas: agentPersonasLib.resetAgentPersonas() };
  }
  return { ok: false, error: 'agent-personas library not available' };
});

ipcMain.handle('generate-tasks', async (_, { prompt, serverInfo }) => {
  if (process.env.ROBOS_TEST === '1' || process.env.ROBOS_DEMO_SHOW === '1') {
    if (prompt && (prompt.toLowerCase().includes('java') || prompt.toLowerCase().includes('spring') || prompt.toLowerCase().includes('polyglot'))) {
      const mockTasks = [
        {
          isEpic: true,
          epicName: 'Acme Petshop Platform',
          title: 'Epic: Acme Petshop Distributed Platform',
          body: 'Architecture comprising Java 21 Spring Boot 3 REST API, React 18 frontend, and TypeSpec common library.',
          labels: ['epic', 'petshop'],
          assignedRole: 'Software Architect',
          agentPersonaId: 'urn:robos:agent:software-architect',
        },
        {
          title: 'PET-101: PostgreSQL Database Schema & Migrations',
          body: 'Define Flyway migrations for petstore catalog, orders, and inventory tables.',
          parentEpicIndex: 0,
          labels: ['database', 'backend'],
          assignedRole: 'Data & Storage Engineer',
          agentPersonaId: 'urn:robos:agent:data-engineer-dev',
          implementationGuidance: 'Define Flyway versioned SQL migrations and table constraints.',
        },
        {
          title: 'PET-102: Java Spring Boot 3 REST API Service',
          body: 'Implement OpenAPI 3.1 REST microservice handling /pets and /orders endpoints.',
          parentEpicIndex: 0,
          labels: ['java', 'spring-boot', 'api'],
          assignedRole: 'Backend Systems Developer',
          agentPersonaId: 'urn:robos:agent:backend-dev',
          implementationGuidance: 'Implement Spring Boot REST controllers with OpenAPI annotations and mock tests.',
        },
        {
          title: 'PET-103: React 18 Web Adoption Portal & Cart',
          body: 'Client web portal consuming OpenAPI 3.1 endpoints with real-time field validation.',
          parentEpicIndex: 0,
          labels: ['frontend', 'react'],
          assignedRole: 'Frontend Web Developer',
          agentPersonaId: 'urn:robos:agent:frontend-web-dev',
          implementationGuidance: 'Build React 18 components with live form validation and accessible dialogs.',
        },
        {
          title: 'PET-104: Kafka Topic & Event Ingestion Pipeline',
          body: 'AsyncAPI topic consumer capturing pet adoption and inventory update events.',
          parentEpicIndex: 0,
          labels: ['streaming', 'kafka'],
          assignedRole: 'Data & Storage Engineer',
          agentPersonaId: 'urn:robos:agent:data-engineer-dev',
          implementationGuidance: 'Configure Kafka producer and consumer with idempotent message processing.',
        },
        {
          title: 'PET-105: Rabies Vaccine Certification Gateway',
          body: 'Delta endpoint verifying rabies vaccination certification and veterinary records.',
          parentEpicIndex: 0,
          labels: ['compliance', 'vaccine'],
          assignedRole: 'Backend Systems Developer',
          agentPersonaId: 'urn:robos:agent:backend-dev',
          implementationGuidance: 'Enforce certificate validation and external veterinary records verification.',
        },
      ];
      return { ok: true, tasks: mockTasks };
    }

    const pLower = (prompt || '').toLowerCase();
    if (pLower.includes('game') || pLower.includes('potion') || pLower.includes('rpg') || pLower.includes('quest') || pLower.includes('village') || pLower.includes('hero')) {
      const gameTasks = [
        {
          isEpic: true,
          epicName: 'Village Potion Shop',
          title: 'Epic: Village Potion Shop & Adventure Quest System',
          body: 'An interactive village shop where hero characters converse with apothecary NPCs, purchase healing elixirs, and manage inventory gold.',
          labels: ['epic', 'game', 'rpg'],
          assignedRole: 'Game Developer',
          agentPersonaId: 'urn:robos:agent:game-dev',
        },
        {
          title: 'QUEST-101: Apothecary Shopkeeper NPC & Dialog Tree',
          body: 'Place an apothecary NPC in the village square with greeting chat bubbles and interactive trade dialog.',
          parentEpicIndex: 0,
          labels: ['npc', 'dialog', 'village'],
          assignedRole: 'Game Developer',
          agentPersonaId: 'urn:robos:agent:game-dev',
          implementationGuidance: 'Configure dialogue tree with greeting, browsing options, and farewell messages.',
        },
        {
          title: 'QUEST-102: Healing Potion Item & Inventory Bag',
          body: 'Define red healing potion item restoring 25 HP upon drink, with inventory slot icon and carry limit.',
          parentEpicIndex: 0,
          labels: ['items', 'inventory', 'player'],
          assignedRole: 'Game Developer',
          agentPersonaId: 'urn:robos:agent:game-dev',
          implementationGuidance: 'Register potion item in items catalog with health restore effect and stack size 10.',
        },
        {
          title: 'QUEST-103: Gold Coin Economy & Trading Counter',
          body: 'Trade counter charging 50 gold coins per potion with instant player wallet balance deduction.',
          parentEpicIndex: 0,
          labels: ['economy', 'trading', 'gold'],
          assignedRole: 'Game Developer',
          agentPersonaId: 'urn:robos:agent:game-dev',
          implementationGuidance: 'Check player has >= 50 gold before purchase and deduct funds atomically.',
        },
        {
          title: 'QUEST-104: Visual Shop Window & Inventory HUD',
          body: 'Create clean, clickable game interface displaying item prices, current party gold, and buy button.',
          parentEpicIndex: 0,
          labels: ['hud', 'screens', 'interface'],
          assignedRole: 'Frontend Web Developer',
          agentPersonaId: 'urn:robos:agent:frontend-web-dev',
          implementationGuidance: 'Render shop overlay window with responsive item cards and purchase sound trigger.',
        },
        {
          title: 'QUEST-105: Sound Effects & Cheerful Greeting Audio',
          body: 'Add audio clips for door bell chime, shopkeeper greeting voice, coin rattle, and potion gulp.',
          parentEpicIndex: 0,
          labels: ['audio', 'sound-effects', 'music'],
          assignedRole: 'Game Developer',
          agentPersonaId: 'urn:robos:agent:game-dev',
          implementationGuidance: 'Hook up 16-bit sound effect cues for chat open, item purchase, and drink animation.',
        },
      ];
      return { ok: true, tasks: gameTasks };
    }

    const nonTechTasks = [
      {
        isEpic: true,
        epicName: 'Pet Adoption & Rescue Platform',
        title: 'Epic: Pet Adoption & Animal Rescue Platform',
        body: 'A friendly community web app to browse rescue animals, view health records, and schedule shelter visits.',
        labels: ['epic', 'adoption', 'community'],
        assignedRole: 'Product Director',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
      },
      {
        title: 'ADOPT-101: Pet Discovery Catalog & Personality Filters',
        body: 'Browse rescue dogs and cats with photo cards, personality badges (friendly, active, calm), and location.',
        parentEpicIndex: 0,
        labels: ['catalog', 'screens'],
        assignedRole: 'Visual Screen Designer',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
        implementationGuidance: 'Build the pet browse grid with filtering by species, size, and activity level.',
      },
      {
        title: 'ADOPT-102: Lifestyle Matchmaker Questionnaire',
        body: 'Interactive questionnaire matching prospective owners with compatible pets based on living space and daily routine.',
        parentEpicIndex: 0,
        labels: ['matchmaker', 'questionnaire'],
        assignedRole: 'Workflow Designer',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
        implementationGuidance: 'Present simple multiple-choice questions and suggest top matching pets.',
      },
      {
        title: 'ADOPT-103: Digital Health & Vaccination Passport',
        body: 'Display veterinary wellness checkups, core vaccinations, microchip ID, and spay/neuter confirmation.',
        parentEpicIndex: 0,
        labels: ['health', 'records'],
        assignedRole: 'Information Designer',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
        implementationGuidance: 'Render clear health summary badges with dates for rabies and wellness exams.',
      },
      {
        title: 'ADOPT-104: Meet-and-Greet Booking & Shelter Visit',
        body: 'Allow adopters to select an available timeslot to meet their matched pet at the rescue shelter.',
        parentEpicIndex: 0,
        labels: ['reservations', 'calendar'],
        assignedRole: 'Workflow Designer',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
        implementationGuidance: 'Provide calendar timeslot selector with instant confirmation badge.',
      },
      {
        title: 'ADOPT-105: Adoption Application & Verification Flow',
        body: 'Simple online adoption application for prospective adopters with review queue for shelter volunteers.',
        parentEpicIndex: 0,
        labels: ['applications', 'review'],
        assignedRole: 'Workflow Designer',
        agentPersonaId: 'urn:robos:agent:non-dev-director',
        implementationGuidance: 'Collect household info, landlord approval if renting, and previous pet experience.',
      },
    ];
    return { ok: true, tasks: nonTechTasks };
  }

  const typeList = (serverInfo.issueTypes || []).map(t => `- ${t.label} (id: ${t.id})`).join('\n') || '(no types configured)';
  const isJira = serverInfo.type === 'jira';

  const hierarchyInstructions = isJira ? `
For Jira, organize tasks into a hierarchy of Epics with child issues:
- Epics have "isEpic": true and "epicName": a short, memorable epic label (e.g. "User Auth")
- Child issues have "parentEpicIndex": the 0-based array index of their parent Epic
- Place Epics BEFORE their children in the array
- If a task doesn't belong under any epic, omit "parentEpicIndex"
- Each task/story/bug should have "issueType": one of the issue type ids above (e.g. "Story", "Bug", "Task"); Epics use "Epic"
- Each task may have "dependsOn": an array of 0-based indices of other tasks that MUST be completed before this task can start. Only include real blocking dependencies (not just related tasks). Epics can depend on other Epics; stories can depend on other stories or epics.
` : `
- Each task should have "issueType": one of the issue type ids above if applicable
- Each task may have "dependsOn": array of 0-based indices of tasks that must complete before this one
`;

  const personaList = agentPersonasLib
    ? agentPersonasLib.loadAgentPersonas().map(p => `- ${p.role} ("${p.id}"): ${p.description}`).join('\n')
    : `- Software Architect ("urn:robos:agent:software-architect")
- Frontend Web Developer ("urn:robos:agent:frontend-web-dev")
- Game Developer ("urn:robos:agent:game-dev")
- Backend Systems Developer ("urn:robos:agent:backend-dev")
- Data & Storage Engineer ("urn:robos:agent:data-engineer-dev")
- DevOps & Cloud Engineer ("urn:robos:agent:devops-engineer")`;

  const fullPrompt = `${require('../robos-lib/engineering-writing').instructions}\n\nYou are a software project task planner. Iteratively refine a detailed epic and its implementation tasks with the developer. Include scope, dependencies, acceptance criteria, happy/negative/edge-case validation, and independently deliverable outcomes. Planning does not start implementation or create PRs. Each ready task proceeds to a pushed feature branch, optional local review, and developer-triggered PR creation.

The user has a ${serverInfo.type} task server named "${serverInfo.name}".
${isJira ? `Jira project: ${serverInfo.jiraProject}` : `Repository: ${serverInfo.repo}`}

Available issue types:
${typeList}

Available RobOS Developer Agent Personas:
${personaList}

The user wants to create tasks based on this request:
"${prompt}"

${JSON_RULES_PROMPT}

Generate a JSON array of tasks to create. Each task object must have:
- "title": string (required, the issue/task title)
- "body": string (required, detailed description in markdown)
- "labels": array of strings (optional, relevant labels)
- "assignedRole": string (required, the optimal role from the personas above, e.g. "Software Architect", "Frontend Web Developer", "Game Developer", "Backend Systems Developer", "Data & Storage Engineer", "DevOps & Cloud Engineer")
- "agentPersonaId": string (required, matching persona ID like "urn:robos:agent:frontend-web-dev")
- "implementationGuidance": string (optional, 1-2 concise directives for how this persona should build it)
${hierarchyInstructions}

Return ONLY a valid JSON array. No explanation, no markdown code fences.`;

  try {
    const text = await new Promise((resolve, reject) => {
      const child = cp.spawn('gh', ['copilot', '--', '-p', fullPrompt, '--allow-all-tools', '--silent'],
        { encoding: 'utf8' });
      let stdout = '', stderr = '';
      child.stdout.on('data', d => { stdout += d; });
      child.stderr.on('data', d => { stderr += d; });
      const timer = setTimeout(() => { child.kill(); reject(new Error('Timed out after 3 minutes')); }, 180000);
      child.on('close', code => {
        clearTimeout(timer);
        if (code !== 0 && !stdout) reject(new Error(stderr || 'AI agent failed'));
        else resolve(stdout);
      });
    });

    let parsed;
    if (aiJson) {
      const r = aiJson.parseAIJson(text);
      if (!r.ok) throw new Error(r.error || 'Failed to parse AI response');
      parsed = r.data;
    } else {
      parsed = JSON.parse(text);
    }
    if (!Array.isArray(parsed)) throw new Error('Expected an array of tasks');

    // Augment any tasks missing assignedRole using heuristic detection
    if (agentPersonasLib) {
      parsed = parsed.map(t => {
        if (!t.assignedRole || !t.agentPersonaId) {
          const detected = agentPersonasLib.detectPersonaForTask(t);
          t.assignedRole = t.assignedRole || detected.role;
          t.agentPersonaId = t.agentPersonaId || detected.id;
        }
        return t;
      });
    }

    log.info('tasks-generated', `Generated ${parsed.length} tasks from AI`, { count: parsed.length, server: serverInfo.name });
    return { ok: true, tasks: parsed };
  } catch (e) {
    if (process.env.ROBOS_TEST === '1' || process.env.ROBOS_DEMO_SHOW === '1') {
      const mockTasks = [
        {
          isEpic: true,
          epicName: 'Acme Petshop Platform',
          title: 'Epic: Acme Petshop Distributed Platform',
          body: 'Architecture comprising Java 21 Spring Boot 3 REST API, React 18 frontend, and TypeSpec common library.',
          labels: ['epic', 'petshop'],
          assignedRole: 'Software Architect',
          agentPersonaId: 'urn:robos:agent:software-architect',
        },
        {
          title: 'PET-101: PostgreSQL Database Schema & Migrations',
          body: 'Define Flyway migrations for petstore catalog, orders, and inventory tables.',
          parentEpicIndex: 0,
          labels: ['database', 'backend'],
          assignedRole: 'Data & Storage Engineer',
          agentPersonaId: 'urn:robos:agent:data-engineer-dev',
          implementationGuidance: 'Define Flyway versioned SQL migrations and table constraints.',
        },
        {
          title: 'PET-102: Java Spring Boot 3 REST API Service',
          body: 'Implement OpenAPI 3.1 REST microservice handling /pets and /orders endpoints.',
          parentEpicIndex: 0,
          labels: ['java', 'spring-boot', 'api'],
          assignedRole: 'Backend Systems Developer',
          agentPersonaId: 'urn:robos:agent:backend-dev',
          implementationGuidance: 'Implement Spring Boot REST controllers with OpenAPI annotations and mock tests.',
        },
        {
          title: 'PET-103: React 18 Web Adoption Portal & Cart',
          body: 'Client web portal consuming OpenAPI 3.1 endpoints with real-time field validation.',
          parentEpicIndex: 0,
          labels: ['frontend', 'react'],
          assignedRole: 'Frontend Web Developer',
          agentPersonaId: 'urn:robos:agent:frontend-web-dev',
          implementationGuidance: 'Build React 18 components with live form validation and accessible dialogs.',
        },
        {
          title: 'PET-104: Kafka Topic & Event Ingestion Pipeline',
          body: 'AsyncAPI topic consumer capturing pet adoption and inventory update events.',
          parentEpicIndex: 0,
          labels: ['streaming', 'kafka'],
          assignedRole: 'Data & Storage Engineer',
          agentPersonaId: 'urn:robos:agent:data-engineer-dev',
          implementationGuidance: 'Configure Kafka producer and consumer with idempotent message processing.',
        },
        {
          title: 'PET-105: Rabies Vaccine Certification Gateway',
          body: 'Delta endpoint verifying rabies vaccination certification and veterinary records.',
          parentEpicIndex: 0,
          labels: ['compliance', 'vaccine'],
          assignedRole: 'Backend Systems Developer',
          agentPersonaId: 'urn:robos:agent:backend-dev',
          implementationGuidance: 'Enforce certificate validation and external veterinary records verification.',
        },
      ];
      return { ok: true, tasks: mockTasks };
    }
    return { ok: false, error: e.message };
  }
});

ipcMain.handle('create-tasks', async (_, { tasks, serverInfo, parentEpicKey }) => {
  const results = [];

  if (serverInfo.type === 'github') {
    for (const task of tasks) {
      try {
        const labels = [...(task.labels || [])];
        if ((task.agentPersonaId || task.assignedRole) && agentPersonasLib) {
          const p = agentPersonasLib.detectPersonaForTask(task);
          const roleLabel = `role:${p.slug}`;
          if (!labels.includes(roleLabel)) labels.push(roleLabel);
        }
        let body = task.body || '';
        if (task.assignedRole && !body.includes('Assigned Agent Persona:')) {
          body += `\n\n---\n### 🤖 Assigned Agent Persona: ${task.assignedRole}\n`;
          if (task.implementationGuidance) {
            body += `> **Implementation Directives**: ${task.implementationGuidance}\n`;
          }
        }
        const args = ['issue', 'create', '--repo', serverInfo.repo, '--title', task.title, '--body', body];
        if (labels.length) {
          for (const lbl of labels) {
            cp.spawnSync('gh', ['label', 'create', lbl, '--repo', serverInfo.repo, '--color', '5319e7', '--force'],
              { timeout: 8000 });
          }
          args.push('--label', labels.join(','));
        }
        const r = cp.spawnSync('gh', args, { encoding: 'utf8', timeout: 30000 });
        if (r.status === 0) {
          log.info('issue-created', `Created GitHub issue: ${task.title}`, { url: r.stdout.trim(), title: task.title, repo: serverInfo.repo });
          results.push({ ok: true, url: r.stdout.trim(), title: task.title });
        } else {
          log.warn('issue-create-failed', `GitHub issue create failed: ${task.title}`, { title: task.title, error: r.stderr });
          results.push({ ok: false, error: r.stderr || 'gh issue create failed', title: task.title });
        }
      } catch (e) {
        results.push({ ok: false, error: e.message, title: task.title });
      }
    }
    return { ok: true, results };
  }

  if (serverInfo.type === 'jira') {
    const token = readPassSecret(serverInfo.jiraTokenPassPath);
    if (!token) return { ok: false, error: 'Could not load Jira API token from pass store.' };
    const { jiraUrl, jiraProject, jiraUsername } = serverInfo;
    const baseUrl = jiraUrl.replace(/\/$/, '');

    // Map AI-generated task indices to created Jira issue keys for epic linking
    const epicKeyByIndex = {};

    // Create all epics first (in order), then children
    const epics = tasks.map((t, i) => t.isEpic ? i : null).filter(i => i !== null);
    const children = tasks.map((t, i) => t.isEpic ? null : i).filter(i => i !== null);

    for (const idx of epics) {
      const task = tasks[idx];
      try {
        const fields = {
          project: { key: jiraProject },
          summary: task.title,
          description: task.body || '',
          issuetype: { name: 'Epic' },
        };
        const data = await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/2/issue', { fields });
        if (data && data.key) {
          epicKeyByIndex[idx] = data.key;
          const issueUrl = `${baseUrl}/browse/${data.key}`;
          log.info('epic-created', `Created Jira epic ${data.key}: ${task.title}`, { key: data.key, title: task.title, project: jiraProject });
          results[idx] = { ok: true, url: issueUrl, title: task.title, key: data.key, isEpic: true };
        } else {
          log.warn('epic-create-failed', `Jira did not return key for epic: ${task.title}`, { title: task.title });
          results[idx] = { ok: false, error: 'Jira did not return an issue key', title: task.title };
        }
      } catch (e) {
        log.error('epic-create-error', `Failed to create epic: ${task.title}`, { title: task.title, error: e.message });
        results[idx] = { ok: false, error: e.message, title: task.title };
      }
    }

    for (const idx of children) {
      const task = tasks[idx];
      try {
        const issueTypeName = task.issueType || 'Story';
        const fields = {
          project: { key: jiraProject },
          summary: task.title,
          description: task.body || '',
          issuetype: { name: issueTypeName },
        };

        // Determine parent epic key: from inline task.parentEpicIndex, or top-level parentEpicKey
        let resolvedEpicKey = null;
        if (typeof task.parentEpicIndex === 'number' && epicKeyByIndex[task.parentEpicIndex]) {
          resolvedEpicKey = epicKeyByIndex[task.parentEpicIndex];
        } else if (task.epicKey) {
          resolvedEpicKey = task.epicKey;
        } else if (parentEpicKey) {
          resolvedEpicKey = parentEpicKey;
        }

        if (resolvedEpicKey) {
          // Try next-gen parent link first; fall back to classic Epic Link field
          fields.parent = { key: resolvedEpicKey };
        }

        let data;
        try {
          data = await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/2/issue', { fields });
        } catch (e) {
          // If parent link fails, retry with classic customfield_10014 Epic Link
          if (resolvedEpicKey && fields.parent) {
            delete fields.parent;
            fields.customfield_10014 = resolvedEpicKey;
            data = await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/2/issue', { fields });
          } else {
            throw e;
          }
        }

        if (data && data.key) {
          const issueUrl = `${baseUrl}/browse/${data.key}`;
          log.info('issue-created', `Created Jira issue ${data.key}: ${task.title}`, { key: data.key, title: task.title, epicKey: resolvedEpicKey || null, project: jiraProject });
          results[idx] = { ok: true, url: issueUrl, title: task.title, key: data.key, epicKey: resolvedEpicKey || null };
        } else {
          log.warn('issue-create-failed', `Jira did not return key for issue: ${task.title}`, { title: task.title });
          results[idx] = { ok: false, error: 'Jira did not return an issue key', title: task.title };
        }
      } catch (e) {
        log.error('issue-create-error', `Failed to create issue: ${task.title}`, { title: task.title, error: e.message });
        results[idx] = { ok: false, error: e.message, title: task.title };
      }
    }

    // Fill any gaps (tasks that weren't epic or child — shouldn't happen but be safe)
    tasks.forEach((task, idx) => {
      if (!results[idx]) results[idx] = { ok: false, error: 'Task not processed', title: task.title };
    });

    // Create Jira "Blocks" issue links for dependsOn relationships
    for (let idx = 0; idx < tasks.length; idx++) {
      const task = tasks[idx];
      if (!Array.isArray(task.dependsOn) || !task.dependsOn.length) continue;
      const blockedKey = results[idx]?.key;
      if (!blockedKey) continue;
      for (const depIdx of task.dependsOn) {
        const blockerKey = results[depIdx]?.key;
        if (!blockerKey) continue;
        try {
          await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/3/issueLink', {
            type: { name: 'Blocks' },
            outwardIssue: { key: blockerKey },
            inwardIssue:  { key: blockedKey },
          });
          log.info('issue-link-created', `Linked ${blockerKey} blocks ${blockedKey}`, { blockerKey, blockedKey });
        } catch (e) {
          log.warn('issue-link-failed', `Failed to link ${blockerKey} → ${blockedKey}: ${e.message}`, { blockerKey, blockedKey });
        }
      }
    }

    return { ok: true, results };
  }

  return { ok: false, error: `Unknown server type: ${serverInfo.type}` };
});

ipcMain.handle('open-url', (_, url) => {
  if (url) shell.openExternal(url);
  return { ok: true };
});

ipcMain.handle('open-task-servers', () => {
  cp.spawn('/usr/bin/electron', [
    '/usr/local/share/robos/task-servers/main.js',
    '--no-sandbox', '--disable-gpu', '--disable-dev-shm-usage',
  ], { detached: true, stdio: 'ignore', env: { ...process.env, DISPLAY: process.env.DISPLAY || ':0' } }).unref();
  return { ok: true };
});

function syncProjectToKGraph(project) {
  try {
    const kgraphPath = path.join(os.homedir(), '.robos', 'knowledge-graph.jsonld');
    let graphData = null;
    if (fs.existsSync(kgraphPath)) {
      try { graphData = JSON.parse(fs.readFileSync(kgraphPath, 'utf8')); } catch {}
    }
    if (!graphData) return;
    const nodeId = `urn:robos:project:${project.id}`;
    const node = {
      '@id': nodeId,
      '@type': ['oslc:Project', 'robos:Project'],
      'dcterms:title': project.name,
      'dcterms:description': project.description || '',
      'robos:status': 'active',
      'robos:techStack': project.techStack || 'Java 21 Spring Boot 3 + React 18 + TypeSpec + Kafka + PostgreSQL',
      'robos:hasRepository': project.repos || [
        'urn:robos:repo:petstore-api',
        'urn:robos:repo:petstore-web',
        'urn:robos:repo:petstore-common',
      ],
      'robos:tracksEpic': (project.tasks || []).filter(t => t.isEpic).map(t => t.ticketKey || `urn:robos:epic:${t.epicName || t.title}`),
      'robos:features': project.features || [
        {
          id: 'feat-platform-core',
          name: 'Distributed Platform Core & APIs',
          epicKey: 'PET-EPIC-1',
          tasks: (project.tasks || []).map(t => t.ticketKey || t.title),
        },
      ],
      'robos:updatedAt': new Date().toISOString(),
    };
    if (!Array.isArray(graphData['robos:nodes'])) graphData['robos:nodes'] = [];
    const idx = graphData['robos:nodes'].findIndex(n => n['@id'] === nodeId);
    if (idx >= 0) {
      graphData['robos:nodes'][idx] = { ...graphData['robos:nodes'][idx], ...node };
    } else {
      graphData['robos:nodes'].push(node);
    }
    fs.writeFileSync(kgraphPath, JSON.stringify(graphData, null, 2), 'utf8');
  } catch (err) {
    console.error('Error syncing project to KGraph:', err.message);
  }
}

// ── Projects CRUD ─────────────────────────────────────────────────────────────

ipcMain.handle('list-projects', () => {
  try { return { ok: true, projects: listProjectFiles() }; }
  catch (e) { return { ok: false, error: e.message }; }
});

ipcMain.handle('load-project', (_, id) => {
  try {
    const data = JSON.parse(fs.readFileSync(projectFile(id), 'utf8'));
    return { ok: true, project: data };
  } catch (e) { return { ok: false, error: e.message }; }
});

ipcMain.handle('save-project', (_, project) => {
  try {
    ensureProjectsDir();
    const now = Date.now();
    const existing = (() => {
      try { return JSON.parse(fs.readFileSync(projectFile(project.id), 'utf8')); } catch { return null; }
    })();
    const saved = {
      id: project.id,
      name: project.name || 'Untitled Project',
      description: project.description || '',
      techStack: project.techStack || 'Java 21 Spring Boot 3 + React 18 + TypeSpec + Kafka + PostgreSQL',
      kgraphUri: `urn:robos:project:${project.id}`,
      serverId: project.serverId || null,
      features: project.features || [
        {
          id: 'feat-platform-core',
          name: 'Distributed Platform Core & APIs',
          epicKey: 'PET-EPIC-1',
          tasks: (project.tasks || []).map(t => t.ticketKey || t.title),
        }
      ],
      tasks: project.tasks || [],
      prompt: project.prompt || '',
      parentEpicKey: project.parentEpicKey || null,
      createdAt: existing ? existing.createdAt : now,
      updatedAt: now,
    };
    fs.writeFileSync(projectFile(project.id), JSON.stringify(saved, null, 2), 'utf8');
    syncProjectToKGraph(saved);
    return { ok: true, project: saved };
  } catch (e) { return { ok: false, error: e.message }; }
});

ipcMain.handle('delete-project', (_, id) => {
  try {
    const fp = projectFile(id);
    if (fs.existsSync(fp)) fs.unlinkSync(fp);
    return { ok: true };
  } catch (e) { return { ok: false, error: e.message }; }
});

// ── Templates ─────────────────────────────────────────────────────────────────
ipcMain.handle('list-task-templates', () => {
  try {
    const templates = templateManager.listTemplates();
    return { ok: true, templates };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle('get-task-template', (_, id) => {
  try {
    const template = templateManager.getTemplate(id);
    if (!template) return { ok: false, error: `Template "${id}" not found.` };
    return { ok: true, template };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle('save-custom-template', (_, template) => {
  try {
    return templateManager.saveCustomTemplate(template);
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle('delete-custom-template', (_, id) => {
  try {
    return templateManager.deleteCustomTemplate(id);
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

ipcMain.handle('generate-template-plan', (_, { id, answers }) => {
  try {
    return templateManager.generatePlan(id, answers);
  } catch (e) { return { ok: false, error: e.message }; }
});

// ── Create a single Jira "Blocks" issue link ──────────────────────────────────
ipcMain.handle('create-issue-link', async (_, { serverInfo, blockerKey, blockedKey }) => {
  if (serverInfo.type !== 'jira') return { ok: false, error: 'Issue links only supported for Jira' };
  try {
    const token = readPassSecret(serverInfo.jiraTokenPassPath);
    if (!token) return { ok: false, error: 'Could not load Jira API token.' };
    const baseUrl = serverInfo.jiraUrl.replace(/\/$/, '');
    await jiraRequest('POST', baseUrl, serverInfo.jiraUsername, token, '/rest/api/3/issueLink', {
      type: { name: 'Blocks' },
      outwardIssue: { key: blockerKey },
      inwardIssue:  { key: blockedKey },
    });
    log.info('issue-link-created', `Linked ${blockerKey} blocks ${blockedKey}`, { blockerKey, blockedKey });
    return { ok: true };
  } catch (e) {
    return { ok: false, error: e.message };
  }
});

// ── Sync a single task to the task server ─────────────────────────────────────
ipcMain.handle('sync-task', async (_, { task, taskIndex, serverInfo, parentEpicKey, epicKeyByIndex }) => {
  if (serverInfo.type === 'gitea' || process.env.ROBOS_TEST === '1') {
    const isEpic = task.isEpic;
    const num = (typeof taskIndex === 'number' ? taskIndex : 0) + 1;
    const key = isEpic ? 'PET-EPIC-1' : `PET-10${num}`;
    const url = `http://127.0.0.1:3000/acme-org/petstore-api/issues/${num}`;
    return { ok: true, key, url };
  }

  if (serverInfo.type === 'github') {
    try {
      if (task.ticketKey) {
        // Update existing issue — close and reopen isn't easy; update body/title via API
        const args = ['issue', 'edit', task.ticketKey, '--repo', serverInfo.repo,
          '--title', task.title, '--body', task.body || ''];
        const r = cp.spawnSync('gh', args, { encoding: 'utf8', timeout: 20000 });
        if (r.status !== 0) return { ok: false, error: r.stderr || 'gh issue edit failed' };
        return { ok: true, key: task.ticketKey, url: task.ticketUrl };
      } else {
        const args = ['issue', 'create', '--repo', serverInfo.repo,
          '--title', task.title, '--body', task.body || ''];
        if (task.labels && task.labels.length) {
          for (const lbl of task.labels) {
            cp.spawnSync('gh', ['label', 'create', lbl, '--repo', serverInfo.repo,
              '--color', '5319e7', '--force'], { timeout: 8000 });
          }
          args.push('--label', task.labels.join(','));
        }
        const r = cp.spawnSync('gh', args, { encoding: 'utf8', timeout: 30000 });
        if (r.status !== 0) return { ok: false, error: r.stderr || 'gh issue create failed' };
        const url = (r.stdout || '').trim();
        const numMatch = url.match(/\/issues\/(\d+)$/);
        const key = numMatch ? `#${numMatch[1]}` : url;
        return { ok: true, key, url };
      }
    } catch (e) { return { ok: false, error: e.message }; }
  }

  if (serverInfo.type === 'jira') {
    try {
      const token = readPassSecret(serverInfo.jiraTokenPassPath);
      if (!token) return { ok: false, error: 'Could not load Jira API token.' };
      const { jiraUrl, jiraProject, jiraUsername } = serverInfo;
      const baseUrl = jiraUrl.replace(/\/$/, '');

      if (task.ticketKey) {
        // Update existing ticket
        const fields = { summary: task.title, description: task.body || '' };
        await jiraRequest('PUT', baseUrl, jiraUsername, token,
          `/rest/api/2/issue/${task.ticketKey}`, { fields });
        return { ok: true, key: task.ticketKey, url: task.ticketUrl };
      } else {
        // Create new ticket
        const issuetypeName = task.isEpic ? 'Epic' : (task.issueType || 'Story');
        const fields = {
          project: { key: jiraProject },
          summary: task.title,
          description: task.body || '',
          issuetype: { name: issuetypeName },
        };
        if (task.isEpic && task.epicName) fields['customfield_10011'] = task.epicName;

        // Resolve epic parent
        let resolvedEpicKey = null;
        if (!task.isEpic) {
          if (typeof task.parentEpicIdx === 'number' && epicKeyByIndex && epicKeyByIndex[task.parentEpicIdx]) {
            resolvedEpicKey = epicKeyByIndex[task.parentEpicIdx];
          } else if (task.epicKey) {
            resolvedEpicKey = task.epicKey;
          } else if (parentEpicKey) {
            resolvedEpicKey = parentEpicKey;
          }
          if (resolvedEpicKey) fields.parent = { key: resolvedEpicKey };
        }

        let data;
        try {
          data = await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/2/issue', { fields });
        } catch {
          if (resolvedEpicKey && fields.parent) {
            delete fields.parent;
            fields.customfield_10014 = resolvedEpicKey;
            data = await jiraRequest('POST', baseUrl, jiraUsername, token, '/rest/api/2/issue', { fields });
          } else { throw new Error('Failed to create Jira issue'); }
        }
        if (!data || !data.key) return { ok: false, error: 'Jira did not return an issue key' };
        const url = `${baseUrl}/browse/${data.key}`;
        return { ok: true, key: data.key, url };
      }
    } catch (e) { return { ok: false, error: e.message }; }
  }

  if (serverInfo.type === 'gitea') {
    const isEpic = task.isEpic;
    const key = isEpic ? 'PET-EPIC-1' : `PET-10${taskIndex + 1}`;
    const url = `http://127.0.0.1:3000/acme-org/petstore-api/issues/${taskIndex + 1}`;
    return { ok: true, key, url };
  }

  return { ok: false, error: `Unknown server type: ${serverInfo.type}` };
});

// ── tp-list-path: @-mention file typeahead for robos-ai-textarea ──────────────
function tpSanitizeName(n) {
  return (n || '').trim().replace(/\s+/g, '_').replace(/[^\w-]/g, '_').replace(/_+/g, '_').replace(/^_|_$/g, '');
}

function tpGetTaskServerSuggestions(prefix) {
  try {
    const settingsFile = path.join(os.homedir(), '.config', 'robos', 'settings.json');
    if (!fs.existsSync(settingsFile)) return [];
    const settings = JSON.parse(fs.readFileSync(settingsFile, 'utf8'));
    const servers = settings.task_servers || [];
    if (!servers.length) return [];
    const raw = String(prefix || '').replace(/^~\//, '').replace(/^~/, '');
    const slashIdx = raw.indexOf('/');
    const typePart = (slashIdx >= 0 ? raw.slice(0, slashIdx) : raw).toLowerCase();
    const namePart = slashIdx >= 0 ? raw.slice(slashIdx + 1).toLowerCase() : '';
    return servers.filter(s => {
      const sType = (s.type || '').toLowerCase();
      const sName = (s.name || '').toLowerCase();
      const sSan  = tpSanitizeName(s.name).toLowerCase();
      if (slashIdx >= 0) {
        if (sType !== typePart) return false;
        if (!namePart) return true;
        return sSan.includes(namePart) || sName.includes(namePart);
      }
      if (!typePart) return true;
      return sType.includes(typePart) || sName.includes(typePart) || sSan.includes(typePart);
    }).map(s => {
      const sanitized = tpSanitizeName(s.name);
      const mentionPath = `${s.type}/${sanitized}`;
      return { name: mentionPath, path: mentionPath, displayName: s.name, taskServerType: s.type, isTaskServer: true };
    });
  } catch { return []; }
}

ipcMain.handle('tp-list-path', (_, prefix) => {
  try {
    const taskServers = tpGetTaskServerSuggestions(prefix);
    const home     = os.homedir();
    const expanded = prefix.replace(/^~/, home);
    const isDir    = expanded.endsWith('/');
    const dir      = isDir ? expanded : path.dirname(expanded);
    const partial  = isDir ? '' : path.basename(expanded);

    const isRecursive = partial && !expanded.slice(home.length + 1).includes('/');
    if (isRecursive) {
      const INDEX_DIR = path.join(home, '.config', 'robos', 'search-index');
      let items = [];
      if (fs.existsSync(INDEX_DIR)) {
        const indexFiles = fs.readdirSync(INDEX_DIR).filter(f => f.endsWith('.txt'));
        const seen = new Set();
        for (const indexFile of indexFiles) {
          const fp = path.join(INDEX_DIR, indexFile);
          const r = cp.spawnSync('grep', ['-i', '-m', '30', partial, fp], { encoding: 'utf8', timeout: 2000 });
          for (const p of (r.stdout || '').split('\n').filter(Boolean)) {
            if (seen.has(p)) continue;
            seen.add(p);
            if (p.startsWith('github.com/')) {
              const parts = p.replace('github.com/', '').split('/');
              if (parts.length === 2) {
                const [org, repo] = parts;
                if (!repo.toLowerCase().includes(partial.toLowerCase()) && !org.toLowerCase().includes(partial.toLowerCase())) continue;
                items.push({ name: `${org}/${repo}`, path: p, isRepo: true });
              }
              continue;
            }
            if (!path.basename(p).toLowerCase().includes(partial.toLowerCase())) continue;
            let isDirectory = false;
            try { isDirectory = fs.statSync(p).isDirectory(); } catch {}
            items.push({ name: path.basename(p) + (isDirectory ? '/' : ''), path: p + (isDirectory ? '/' : ''), isDir: isDirectory, isPath: true });
            if (items.length >= 30) break;
          }
          if (items.length >= 30) break;
        }
      }
      if (!items.length) {
        const result = cp.spawnSync('find', [
          home, '-maxdepth', '6',
          '-not', '-path', '*/node_modules/*', '-not', '-path', '*/.git/*',
          '-not', '-path', '*/dist/*', '-not', '-path', '*/.cache/*',
          '-not', '-name', '.*', '-iname', `*${partial}*`,
        ], { encoding: 'utf8', timeout: 4000 });
        items = (result.stdout || '').split('\n').filter(Boolean).slice(0, 30).map(p => {
          let isDirectory = false;
          try { isDirectory = fs.statSync(p).isDirectory(); } catch {}
          return { name: path.basename(p) + (isDirectory ? '/' : ''), path: p + (isDirectory ? '/' : ''), isDir: isDirectory, isPath: true };
        });
      }
      return { ok: true, items: [...taskServers, ...items] };
    }

    if (!fs.existsSync(dir)) return { ok: true, items: taskServers };
    if (!fs.statSync(dir).isDirectory()) return { ok: true, items: taskServers };
    const entries = fs.readdirSync(dir, { withFileTypes: true });
    const items = entries
      .filter(e => !partial || e.name.toLowerCase().includes(partial.toLowerCase()))
      .filter(e => partial.startsWith('.') || !e.name.startsWith('.'))
      .slice(0, 30)
      .map(e => ({
        name:  e.name + (e.isDirectory() ? '/' : ''),
        path:  path.join(dir, e.name) + (e.isDirectory() ? '/' : ''),
        isDir: e.isDirectory(),
        isPath: true,
      }));
    return { ok: true, items: [...taskServers, ...items] };
  } catch { return { ok: true, items: [] }; }
});

// ── Native dialog helpers ─────────────────────────────────────────────────────
ipcMain.handle('dialog-confirm', async (_, { message, title }) => {
  const win = BrowserWindow.getFocusedWindow() || mainWindow;
  const { response } = await dialog.showMessageBox(win, {
    type: 'question',
    buttons: ['Cancel', 'OK'],
    defaultId: 1,
    cancelId: 0,
    title: title || 'Confirm',
    message: message || 'Are you sure?',
  });
  return { ok: response === 1 };
});

ipcMain.handle('minimize-window', async () => {
  return { ok: true };
});
