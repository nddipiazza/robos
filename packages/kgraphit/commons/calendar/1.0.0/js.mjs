const DAY = 86_400_000;
export const addDays = (at, days) => new Date(Date.parse(at) + days * DAY).toISOString();
export const daysBetween = (from, to) => Math.trunc((Date.parse(to) - Date.parse(from)) / DAY) + 0;
export const isWeekend = at => [0, 6].includes(new Date(at).getUTCDay());
