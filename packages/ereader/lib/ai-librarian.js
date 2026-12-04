'use strict';

/**
 * RobOS eReader — Optional AI Reading List Builder & Virtual Librarian
 *
 * Uses `robos-lib/ai-agent` (which enforces the Prompt Security Guard) when the user
 * explicitly clicks the AI Reading List button. The app works 100% without AI.
 */

const path = require('node:path');

function loadAiAgent() {
  const candidates = [
    process.env.ROBOS_LIB_PATH && path.join(process.env.ROBOS_LIB_PATH, 'ai-agent'),
    path.resolve(__dirname, '..', '..', 'robos-lib', 'ai-agent'),
    '/usr/local/share/robos/robos-lib/ai-agent',
  ].filter(Boolean);
  for (const p of candidates) {
    try { return require(p); } catch {}
  }
  return null;
}

async function generateAiReadingList({ prompt, books = [], agentOptions = {} } = {}) {
  const cleanPrompt = String(prompt || '').trim();
  if (!cleanPrompt) throw new Error('Describe the mood, topic, or reading goal first.');
  if (!books.length) throw new Error('Add books to your library first.');

  const catalogSlice = books.slice(0, 350).map(b => ({
    id: b.id,
    title: b.title,
    author: b.author || 'Unknown Author',
    series: b.series ? `${b.series}${b.seriesIndex != null ? ` #${b.seriesIndex}` : ''}` : undefined,
    format: b.bookFormat,
    genre: b.genre,
    year: b.year || undefined,
  }));

  const aiAgent = loadAiAgent();
  if (aiAgent && typeof aiAgent.ask === 'function') {
    const fullPrompt = [
      'You are the RobOS Virtual Librarian inside RobOS eReader.',
      'Pick 4 to 12 books from ONLY the JSON catalog below that best match the reader request, ordered in the ideal reading sequence.',
      'Return ONLY valid JSON with shape: {"name": "<short shelf title>", "description": "<1-2 sentence curator note>", "bookIds": ["<id>", ...]}.',
      '',
      `Reader request: ${cleanPrompt}`,
      '',
      `Library catalog (${catalogSlice.length} books):`,
      JSON.stringify(catalogSlice),
    ].join('\n');

    const raw = await aiAgent.ask(fullPrompt, agentOptions || {});
    const text = typeof raw === 'string' ? raw : (raw?.text || raw?.output || JSON.stringify(raw));
    const jsonMatch = String(text || '').match(/\{[\s\S]*\}/);
    if (jsonMatch) {
      const parsed = JSON.parse(jsonMatch[0]);
      const validIds = new Set(books.map(b => b.id));
      const picked = (Array.isArray(parsed.bookIds) ? parsed.bookIds : []).filter(id => validIds.has(id));
      if (picked.length > 0) {
        return {
          name: parsed.name || `AI Shelf: ${cleanPrompt.slice(0, 32)}`,
          description: parsed.description || `Curated for: ${cleanPrompt}`,
          bookIds: picked,
          engine: 'ai-agent',
        };
      }
    }
  }

  // Deterministic keyword-grounded fallback if no CLI agent is signed in
  const words = cleanPrompt.toLowerCase().split(/\W+/).filter(w => w.length >= 3);
  const scored = books.map((b) => {
    const hay = `${b.title} ${b.author || ''} ${b.series || ''} ${b.genre || ''} ${b.overview || ''}`.toLowerCase();
    let score = 0;
    for (const w of words) {
      if (hay.includes(w)) score += 3;
    }
    if (b.seriesIndex === 1) score += 1;
    return { id: b.id, score };
  }).filter(x => x.score > 0).sort((a, b) => b.score - a.score);

  const chosen = (scored.length ? scored : books.slice(0, 8)).slice(0, 10).map(x => x.id);
  return {
    name: `Curated: ${cleanPrompt.slice(0, 36)}`,
    description: `Matched ${chosen.length} books from your library for “${cleanPrompt}”.`,
    bookIds: chosen,
    engine: 'local-curator',
  };
}

module.exports = { generateAiReadingList };
