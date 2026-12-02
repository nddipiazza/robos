'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const difficulties = ['easy', 'medium', 'hard', 'brutal', 'brutal_plus'];

function rtsAdapter() {
  const projectOptions = [
    process.env.ROBOS_RTS_GAME_PROJECT,
    path.resolve(__dirname, '../../../games/robos-rts'),
    path.resolve(__dirname, '../game-runtime/robos-rts'),
  ].filter(Boolean);
  const project = projectOptions.find(dir => fs.existsSync(path.join(dir, 'scripts/RTSDedicated.gd')));
  const executable = process.env.ROBOS_GAME_GODOT || path.join(os.homedir(), '.local', 'share', 'robos', 'game-host-services', 'bin', 'godot');
  return {
    id: 'robos-rts',
    name: 'Starfall Command',
    capacity: 2,
    transport: 'enet-udp',
    ready: Boolean(project && fs.existsSync(executable)),
    options: { mission: 'lantern-vault', difficulties, intensity: { min: 1, max: 6 } },
    parse(value) {
      if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
      const { mission = 'lantern-vault', difficulty = 'medium', intensity = 0 } = value;
      if (mission !== 'lantern-vault' || !difficulties.includes(difficulty)) return null;
      if (!Number.isInteger(intensity) || (difficulty === 'brutal_plus' ? intensity < 1 || intensity > 6 : intensity !== 0)) return null;
      return { mission, difficulty, intensity };
    },
    launch() {
      return { executable, args: ['--headless', '--max-fps', '64', '--path', project, '--script', 'res://scripts/RTSDedicated.gd'] };
    },
  };
}

module.exports = { adapters: () => [rtsAdapter()] };
