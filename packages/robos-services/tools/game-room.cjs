'use strict';
const { gameRequest } = require('../lib/game-api.cjs');

(async () => {
  let input = '';
  for await (const chunk of process.stdin) {
    input += chunk;
    if (input.length > 65536) throw new Error('Request too large');
  }
  console.log(JSON.stringify({ ok: true, result: await gameRequest(JSON.parse(input)) }));
})().catch(error => { console.log(JSON.stringify({ ok: false, error: error.message })); });
