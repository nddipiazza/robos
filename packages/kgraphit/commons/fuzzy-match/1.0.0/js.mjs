const fold = s => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
const words = s => fold(s).split(/[^\p{L}\p{N}]+/u).filter(Boolean);
// Edits needed to turn a into b, where swapping two neighbors counts as one.
const distance = (a, b) => {
  const d = [Array.from({ length: b.length + 1 }, (_, j) => j)];
  for (let i = 1; i <= a.length; i++) {
    d[i] = [i];
    for (let j = 1; j <= b.length; j++) {
      d[i][j] = Math.min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && a[i - 1] === b[j - 2] && a[i - 2] === b[j - 1]) d[i][j] = Math.min(d[i][j], d[i - 2][j - 2] + 1);
    }
  }
  return d[a.length][b.length];
};
export const matches = (text, query) => {
  const body = words(text);
  return words(query).every(q => {
    const slack = q.length < 4 ? 0 : q.length < 8 ? 1 : 2;
    return body.some(w => w.includes(q) || (Math.abs(w.length - q.length) <= slack && distance(w, q) <= slack));
  });
};
