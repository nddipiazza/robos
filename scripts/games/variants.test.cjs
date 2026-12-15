'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { configureVariant, preset } = require('./build.cjs');

test('standalone campaign staging selects its campaign and excludes unrelated content', () => {
  const project = fs.mkdtempSync(path.join(os.tmpdir(), 'standalone-stage-'));
  try {
    fs.mkdirSync(path.join(project, 'cartridges'));
    fs.mkdirSync(path.join(project, 'assets/movies'), { recursive: true });
    fs.writeFileSync(path.join(project, 'project.godot'), '[application]\nconfig/name="Original"\n');
    fs.writeFileSync(path.join(project, 'cartridges/sample-campaign.cartridge.json'), '{"introMovie":"res://assets/movies/campaign.ogv"}');
    fs.writeFileSync(path.join(project, 'cartridges/custom-quest.cartridge.json'), '{}');
    fs.writeFileSync(path.join(project, 'assets/movies/campaign.ogv'), 'retained');
    fs.writeFileSync(path.join(project, 'assets/movies/unrelated.ogv'), 'excluded');
    configureVariant(project, { title: 'Sample Campaign', cartridge: 'sample-campaign' });
    const config = fs.readFileSync(path.join(project, 'project.godot'), 'utf8');
    assert.match(config, /config\/name="Sample Campaign"/);
    assert.match(config, /standalone\/cartridge="sample-campaign"/);
    assert.deepEqual(fs.readdirSync(path.join(project, 'cartridges')), ['sample-campaign.cartridge.json']);
    assert.deepEqual(fs.readdirSync(path.join(project, 'assets/movies')), ['campaign.ogv']);
  } finally { fs.rmSync(project, { recursive: true, force: true }); }
});

test('web exports run single-threaded without cross-origin isolation', () => {
  const config = preset('web', 'tabletop-rpg');
  assert.match(config, /platform="Web"/);
  assert.match(config, /variant\/thread_support=false/);
  assert.match(config, /progressive_web_app\/enabled=false/);
  assert.match(config, /include_filter="[^"]*\*\.wav"/);
  assert.match(preset('windows', 'robos-rts'), /include_filter="[^"]*\*\.wav"/);
});
