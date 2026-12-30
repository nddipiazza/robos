// The store capability in JavaScript mode: tables in memory with an optional JSON file behind them.
// A transaction either happens completely or not at all, on disk too (write to a temporary file, then rename).

export function openStore({ load, save } = {}) {
  const saved = load?.() || {};
  const tables = new Map(Object.entries(saved).map(([name, rows]) => [name, new Map(rows.map(r => [r.id, Object.freeze(r)]))]));
  const table = name => { if (!tables.has(name)) tables.set(name, new Map()); return tables.get(name); };
  let undo = null;
  const write = (name, id, row) => {
    if (!undo) throw new Error('Writes need a transaction');
    const rows = table(name), before = rows.get(id);
    undo.push(() => (before ? rows.set(id, before) : rows.delete(id)));
    if (row) rows.set(id, Object.freeze(row)); else rows.delete(id);
    return row;
  };
  return {
    empty: !load || !Object.keys(saved).length,
    get: (name, id) => table(name).get(id) || null,
    all: name => [...table(name).values()],
    put: (name, row) => write(name, row.id, row),
    remove: (name, id) => { write(name, id, null); },
    transaction(fn) {
      if (undo) return fn(); // a module called by another joins its caller's transaction
      undo = [];
      try {
        const result = fn();
        if (undo.length && save) save(Object.fromEntries([...tables].map(([n, rows]) => [n, [...rows.values()]])));
        return result;
      } catch (e) {
        for (const back of undo.reverse()) back();
        throw e;
      } finally { undo = null; }
    },
  };
}
