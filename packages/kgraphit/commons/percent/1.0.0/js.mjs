export const of = (amount, percent) => Math.floor((amount * percent + 50) / 100);
export const off = (amount, percent) => amount - of(amount, percent);
