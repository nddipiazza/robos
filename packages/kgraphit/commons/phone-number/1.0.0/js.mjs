export const tidy = text => (text.trim().startsWith('+') ? '+' : '') + text.replace(/\D/g, '');
export const isValid = text => /^\+?[\d\s().-]+$/.test(text.trim()) && /^\+?\d{7,15}$/.test(tidy(text));
