const fold = s => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
export const matches = (text, query) => {
  const body = fold(text);
  return fold(query).split(/\s+/).every(word => body.includes(word));
};
