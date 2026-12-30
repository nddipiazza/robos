export const maskEmail = text => { const m = text.match(/^([^\s@])[^\s@]*(@[^\s@]+)$/); return m ? `${m[1]}•••${m[2]}` : '•••'; };
export const lastFour = text => '•••' + (text.length > 4 ? text.slice(-4) : '');
