// Opens the "Prove human origins" record, filters it, and jumps from a note to the passage it changed.
(() => {
  const dialog = document.getElementById('proof');
  if (!dialog) return;
  const open = () => { if (!dialog.open) dialog.showModal(); };
  const openFromHash = () => { if (location.hash === '#proof') open(); };

  document.querySelectorAll('[data-proof-open]').forEach(b => b.addEventListener('click', open));
  dialog.querySelector('[data-proof-close]').addEventListener('click', () => dialog.close());
  dialog.addEventListener('click', e => {
    if (e.target === dialog) dialog.close();
    if (e.target.closest('[data-proof-passage]')) dialog.close();
  });
  // Drop #proof on close so the button and the link both work again.
  dialog.addEventListener('close', () => {
    if (location.hash === '#proof') history.replaceState(null, '', location.pathname + location.search);
  });

  const filter = dialog.querySelector('[data-proof-filter]');
  filter.closest('label').hidden = false;
  const apply = () => {
    dialog.querySelectorAll('.proof-day').forEach(day => {
      day.querySelectorAll('li').forEach(li => { li.hidden = filter.checked && !li.hasAttribute('data-here'); });
      day.hidden = !day.querySelector('li:not([hidden])');
    });
  };
  filter.addEventListener('change', apply);
  apply();

  addEventListener('hashchange', openFromHash);
  openFromHash();
})();
