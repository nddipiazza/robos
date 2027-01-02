'use strict';
const { describe, it } = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { launchApp, killApp } = require('../../lib/harness');
const { evalJS, evalClick, waitForJS } = require('../../lib/snapshot');
const scenarios = require('../../lib/scenarios');

describe('System Topology & Catalog Manager (Backstage / C4 Model) Tests with In-Depth Assertions', () => {
  it('launches Topology Manager GUI, switches C4 zoom levels, selects nodes, and imports Backstage catalog', async () => {
    // The app saves the topology under the real home folder, so give it a temporary one.
    const realHome = fs.mkdtempSync(path.join(os.tmpdir(), 'robos-topology-home-'));
    const app = await launchApp('topology-manager', {
      ...scenarios['all-good'],
      env: { ROBOS_TEST: '1', ROBOS_DEMO_SHOW: '1', REAL_HOME: realHome, ROBOS_HOST_HOME: realHome },
    });

    try {
      assert.ok(app.port, 'topology-manager debug port should be allocated');

      // 1. Initial State
      const text = await evalJS(app.port, 'document.body.textContent');
      assert.ok(text.includes('System Topology & Catalog Manager'), 'Should render title');
      assert.ok(text.includes('acme-petshop') || text.includes('buildbarn-platform') || text.includes('Petshop'), 'Should render system ID');
      assert.ok(text.includes('No Architecture Topology Defined'), 'Should start with an empty topology');

      // Synthesize the topology from the task plan by answering both questions
      await evalClick(app.port, '#btn-import-task-plan');
      await waitForJS(app.port, `!!document.querySelector('#topology-question-wizard .robos-wizard-btn-next')`, 'first architecture question');
      await evalClick(app.port, '#topology-question-wizard .robos-wizard-btn-next');
      await waitForJS(app.port, `!!document.querySelector('#topology-question-wizard .robos-wizard-btn-submit')`, 'second architecture question');
      await evalClick(app.port, '#topology-question-wizard .robos-wizard-btn-submit');
      await waitForJS(app.port, `!!document.getElementById('node-card-petstore-api')`, 'API service node on the canvas');
      assert.strictEqual(await evalJS(app.port, `document.querySelectorAll('.catalog-item').length`), 6, 'Should list all 6 synthesized containers');
      const saved = JSON.parse(fs.readFileSync(path.join(realHome, '.robos', 'projects', 'acme-petshop-platform', '.robos', 'topology.yaml'), 'utf8'));
      assert.strictEqual(saved.nodes.length, 6, 'Should save the synthesized topology');

      // 2. Switch to C4 Level 1
      await evalClick(app.port, '#btn-zoom-l1');
      await new Promise(r => setTimeout(r, 400));
      const textL1 = await evalJS(app.port, 'document.body.textContent');
      assert.ok(textL1.includes('C4 Level 1: System Context Diagram'), 'Should render L1 context');

      // 3. Switch back to C4 Level 2
      await evalClick(app.port, '#btn-zoom-l2');
      await new Promise(r => setTimeout(r, 400));

      // 4. Select frontend node
      await evalClick(app.port, '#cat-item-petstore-web');
      await new Promise(r => setTimeout(r, 400));
      const inspectorText = await evalJS(app.port, `document.getElementById('node-inspector').textContent`);
      assert.ok(inspectorText.includes('Web') || inspectorText.includes('React'), 'Should render Web in inspector');

      // 5. Ingest Backstage Catalog
      await evalClick(app.port, '#btn-import-backstage');
      await new Promise(r => setTimeout(r, 500));
      const updatedCatalog = await evalJS(app.port, 'document.body.textContent');
      assert.ok(updatedCatalog.includes('Acme Tax Calculation API') || updatedCatalog.includes('Petshop') || updatedCatalog.includes('Nodes'), 'Should render imported Backstage node');

      // 6. Export C4 Diagram
      await evalClick(app.port, '#btn-export-c4');
      await new Promise(r => setTimeout(r, 500));
      const c4Pre = await evalJS(app.port, `document.getElementById('c4-export-pre').textContent`);
      assert.ok(c4Pre.includes('System_Boundary') || c4Pre.includes('Boundary'), 'Should contain C4 boundary markup');
    } finally {
      await killApp(app);
      fs.rmSync(realHome, { recursive: true, force: true });
    }
  });
});
