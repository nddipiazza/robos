/**
 * Test scenarios for RobOS security apps.
 */
'use strict';

const FAKE_PUBKEY  = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFakeDevKeyForHarnessTestingOnly robos@dev-harness';
const FAKE_PRIVKEY = '-----BEGIN OPENSSH PRIVATE KEY-----\nb3BlbnNzaC1rZXktdjEAAAAA (fake dev key — not real)\n-----END OPENSSH PRIVATE KEY-----\n';

module.exports = {
  'all-good': {
    name: 'all-good',
    description: 'All credentials healthy',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: true,
    passEntries: { 'work/github-token': 'ghp_fake123' },
    gpgAgent: true,
  },

  'fresh-install': {
    name: 'fresh-install',
    description: 'Completely fresh system — no keys, no pass, no git config',
    ghAuth: false,
    sshKey: null,
    gitConfig: null,
    passReady: false,
    gpgAgent: false,
  },

  'no-gh-auth': {
    name: 'no-gh-auth',
    description: 'gh CLI not authenticated',
    ghAuth: false,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: true,
    gpgAgent: true,
  },

  'no-ssh-key': {
    name: 'no-ssh-key',
    description: 'No SSH key on disk',
    ghAuth: true,
    sshKey: null,
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: true,
    gpgAgent: true,
  },

  'pass-not-initialized': {
    name: 'pass-not-initialized',
    description: 'No pass store, no GPG keys',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: false,
    gpgAgent: false,
  },

  'pass-locked': {
    name: 'pass-locked',
    description: 'Pass store exists but GPG cache is inactive',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: true,
    passEntries: { 'work/github-token': 'ghp_fake', 'personal/email': 'secret' },
    gpgAgent: true,
  },

  // ── Pass Manager (KeePassXC .kdbx vault, see lib/kdbx-fixture.js) ─────────

  'kdbx-not-initialized': {
    name: 'kdbx-not-initialized',
    description: 'No .kdbx vault yet: Pass Manager shows the setup panel',
    kdbx: {},
  },

  'kdbx-locked': {
    name: 'kdbx-locked',
    description: 'A .kdbx vault exists but is locked: Pass Manager shows the unlock panel',
    kdbx: {
      password: 'robos-test-master-pw',
      entries: {
        'work/github-token': { password: 'ghp_fake123', username: 'dev-user', url: 'https://github.com' },
        'personal/email': 'fake-mail-secret',
      },
    },
  },

  'kdbx-unlocked': {
    name: 'kdbx-unlocked',
    description: 'An unlocked .kdbx vault with entries in groups and at the root',
    kdbx: {
      password: 'robos-test-master-pw',
      unlocked: true,
      entries: {
        'work/github-token': { password: 'ghp_fake123', username: 'dev-user', url: 'https://github.com', notes: 'Fixture entry' },
        'work/cloud/aws-prod': { password: 'fake-aws-secret', username: 'deploy-bot' },
        'personal/email': 'fake-mail-secret',
        'wifi-home': 'fake-wifi-psk',
      },
    },
  },

  'all-broken': {
    name: 'all-broken',
    description: 'Everything is broken — stress test error states',
    ghAuth: false,
    sshKey: null,
    gitConfig: null,
    passReady: false,
    gpgAgent: false,
  },

  'git-config-missing': {
    name: 'git-config-missing',
    description: 'No git user.name/email configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: null,
    passReady: true,
    gpgAgent: true,
  },

  // ── Task server scenarios ──────────────────────────────────────────────────

  'no-task-servers': {
    name: 'no-task-servers',
    description: 'No task servers configured — empty state',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'github-task-server': {
    name: 'github-task-server',
    description: 'One GitHub task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
        gh_labels: [],
      }],
    },
  },

  'jira-task-server': {
    name: 'jira-task-server',
    description: 'One Jira task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'jira-1',
        type: 'jira',
        name: 'Acme Jira',
        url: 'https://acme.atlassian.net',
        username: 'dev@acme.com',
        token_pass_path: 'acme/jira-token',
        projects: ['BBF'],
      }],
    },
  },

  // ── Issue manager scenarios ────────────────────────────────────────────────

  'issue-manager-no-config': {
    name: 'issue-manager-no-config',
    description: 'Issue manager with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  // ── PR review / CI monitor / Stage demo scenarios ───────────────────────

  'pr-review-no-config': {
    name: 'pr-review-no-config',
    description: 'PR review with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'pr-review-github': {
    name: 'pr-review-github',
    description: 'PR review with a GitHub task server',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
      }],
      active_task_server: 'gh-1',
    },
  },

  'ci-monitor-no-config': {
    name: 'ci-monitor-no-config',
    description: 'CI monitor with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'ci-monitor-github': {
    name: 'ci-monitor-github',
    description: 'CI monitor with a GitHub task server',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
      }],
      active_task_server: 'gh-1',
    },
  },

  'stage-demo-no-config': {
    name: 'stage-demo-no-config',
    description: 'Stage demo viewer with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'stage-demo-github': {
    name: 'stage-demo-github',
    description: 'Stage demo viewer with a GitHub task server',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
      }],
      active_task_server: 'gh-1',
    },
  },

  // ── Task planner / implementer scenarios ───────────────────────────────────

  'task-planner-no-config': {
    name: 'task-planner-no-config',
    description: 'Task planner with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'task-planner-github': {
    name: 'task-planner-github',
    description: 'Task planner against a GitHub task server with seeded issue types',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
        issue_types: [
          { id: 'bug', label: 'Bug', color: '#e11d48' },
          { id: 'feature', label: 'Feature', color: '#2563eb' },
          { id: 'chore', label: 'Chore', color: '#cfd3d7' },
        ],
      }],
      active_task_server: 'gh-1',
    },
  },

  'task-planner-jira': {
    name: 'task-planner-jira',
    description: 'Task planner against a Jira task server with epics support',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    passReady: true,
    passEntries: { 'robos-acme-inc/jira-token': 'fake-jira-token-for-test' },
    settings: {
      task_servers: [{
        id: 'jira-1',
        type: 'jira',
        name: 'Acme Jira',
        url: 'https://robos-acme.atlassian.net',
        username: 'dev@robos-acme.com',
        token_pass_path: 'robos-acme-inc/jira-token',
        projects: ['KAN'],
        issue_types: [
          { id: 'Epic',  label: 'Epic',  color: '#a78bfa' },
          { id: 'Story', label: 'Story', color: '#3b82f6' },
          { id: 'Task',  label: 'Task',  color: '#22c55e' },
          { id: 'Bug',   label: 'Bug',   color: '#ef4444' },
        ],
      }],
      active_task_server: 'jira-1',
    },
  },

  'task-implementer-no-config': {
    name: 'task-implementer-no-config',
    description: 'Task implementer with no task server configured',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: { task_servers: [] },
  },

  'task-implementer-jira': {
    name: 'task-implementer-jira',
    description: 'Task implementer against real Acme Inc Jira — KAN project',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'RobOS Demo', email: 'demo@example.com' },
    passReady: true,
    passEntries: {
      'robos-acme-inc/jira-token': process.env.JIRA_TOKEN || '',
    },
    settings: {
      task_servers: [{
        id: 'jira-acme-1',
        type: 'jira',
        name: 'Acme Inc Jira',
        url: 'https://robos-acme.atlassian.net',
        username: process.env.JIRA_USER || 'demo@example.com',
        token_pass_path: 'robos-acme-inc/jira-token',
        projects: ['KAN'],
      }],
      active_task_server: 'jira-acme-1',
    },
    files: {
      '.claude/.credentials.json': { claudeAiOauth: { accessToken: 'stub' } },
      '.config/robos/task-implementer-agent.json': { provider: 'claude', model: '', effort: '' },
    },
  },

  'task-implementer-github': {
    name: 'task-implementer-github',
    description: 'Task implementer against a GitHub task server (issues come from gh stub)',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
      }],
      active_task_server: 'gh-1',
    },
    files: {
      '.claude/.credentials.json': { claudeAiOauth: { accessToken: 'stub' } },
      '.config/robos/task-implementer-agent.json': { provider: 'claude', model: '', effort: '' },
    },
  },

  'issue-manager-github': {
    name: 'issue-manager-github',
    description: 'Issue manager with a GitHub task server',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'Dev User', email: 'dev@example.com' },
    settings: {
      task_servers: [{
        id: 'gh-1',
        type: 'github',
        name: 'Acme GitHub',
        gh_api_url: 'https://api.github.com',
        use_gh_cli: true,
        gh_org: 'acme-corp',
        gh_repo: 'buildbarn-forms',
        repos: [{ org: 'acme-corp', repo: 'buildbarn-forms' }],
        issue_types: [
          { id: 'bug', label: 'Bug', color: '#e11d48' },
          { id: 'feature', label: 'Feature', color: '#2563eb' },
        ],
        workflows: [{
          id: 'wf-bug',
          name: 'Bug Workflow',
          type_id: 'bug',
          states: [
            { id: 'triage', label: 'Triage', color: '#f59e0b', is_initial: true },
            { id: 'in-progress', label: 'In Progress', color: '#3b82f6' },
            { id: 'done', label: 'Done', color: '#22c55e' },
          ],
          transitions: [
            { from: 'triage', to: 'in-progress' },
            { from: 'in-progress', to: 'done' },
          ],
        }],
      }],
      active_task_server: 'gh-1',
    },
  },

  'task-planner-jira-live': {
    name: 'task-planner-jira-live',
    description: 'Task planner against the real Acme Jira — creates actual tickets in KAN',
    ghAuth: true,
    sshKey: { public: FAKE_PUBKEY, private: FAKE_PRIVKEY },
    gitConfig: { name: 'RobOS Demo', email: 'demo@example.com' },
    passReady: true,
    passEntries: {
      'robos-acme-inc/jira-token': process.env.JIRA_TOKEN || '',
    },
    settings: {
      task_servers: [{
        id: 'jira-1',
        type: 'jira',
        name: 'Acme Jira',
        url: 'https://robos-acme.atlassian.net',
        username: process.env.JIRA_USER || 'demo@example.com',
        token_pass_path: 'robos-acme-inc/jira-token',
        projects: ['KAN'],
        jira_project: 'KAN',
        issue_types: [
          { id: 'Epic',  label: 'Epic',  color: '#a78bfa' },
          { id: 'Story', label: 'Story', color: '#3b82f6' },
          { id: 'Task',  label: 'Task',  color: '#22c55e' },
          { id: 'Bug',   label: 'Bug',   color: '#ef4444' },
        ],
      }],
      active_task_server: 'jira-1',
    },
  },
};
