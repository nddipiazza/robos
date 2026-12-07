'use strict';

const chapterElements = [...document.querySelectorAll('[data-lesson]')];
const progressPanel = document.querySelector('.jrpg-progress');
const meter = document.querySelector('#jrpg-meter');
const count = document.querySelector('#jrpg-progress-count');
const storageKey = 'robos-godot-jrpg-development-v1';

let progress = {};
try {
  const saved = JSON.parse(localStorage.getItem(storageKey) || '{}');
  if (saved && typeof saved === 'object' && !Array.isArray(saved)) progress = saved;
} catch {
  // The course remains usable when storage is unavailable.
}

const links = new Map([...document.querySelectorAll('.jrpg-toc ol a')].map(link => [link.hash.slice(1), link]));

function updateProgress() {
  let complete = 0;
  for (const chapter of chapterElements) {
    const state = progress[chapter.id];
    const labs = [...chapter.querySelectorAll('[data-lab]')];
    const done = Boolean(state?.quiz && labs.every(lab => state.labs?.[lab.dataset.lab]));
    links.get(chapter.id)?.closest('li').classList.toggle('jrpg-done', done);
    if (done) complete += 1;
  }
  meter.value = complete;
  count.textContent = complete + ' of ' + chapterElements.length + ' lessons complete';
  try {
    localStorage.setItem(storageKey, JSON.stringify(progress));
  } catch {
    // Progress stays available for the current page session.
  }
}

for (const chapter of chapterElements) {
  const saved = progress[chapter.id];
  const state = saved && typeof saved === 'object' ? saved : { labs: {}, quiz: false };
  if (!state.labs || typeof state.labs !== 'object') state.labs = {};
  progress[chapter.id] = state;

  for (const lab of chapter.querySelectorAll('[data-lab]')) {
    lab.hidden = false;
    lab.checked = Boolean(state.labs[lab.dataset.lab]);
    lab.addEventListener('change', () => {
      state.labs[lab.dataset.lab] = lab.checked;
      updateProgress();
    });
  }

  const quiz = chapter.querySelector('[data-quiz]');
  const answer = chapter.querySelector('.jrpg-answer');
  const feedback = quiz.querySelector('.jrpg-feedback');
  const correctInput = quiz.querySelector('[data-correct]');

  function showCorrect() {
    correctInput.checked = true;
    answer.open = true;
    feedback.textContent = 'Correct.';
  }

  quiz.hidden = false;
  if (state.quiz) showCorrect();
  quiz.addEventListener('submit', event => {
    event.preventDefault();
    const picked = quiz.querySelector(':checked');
    if (picked !== correctInput) {
      feedback.textContent = 'Try again. Compare your choice with the lab result.';
      return;
    }
    state.quiz = true;
    showCorrect();
    updateProgress();
  });
}

const toc = document.querySelector('.jrpg-toc');
if (window.matchMedia('(max-width: 820px)').matches) toc.open = false;
const currentLessonLink = links.get(window.location.hash.slice(1));
if (currentLessonLink) currentLessonLink.closest('.jrpg-toc-unit').open = true;

progressPanel.hidden = false;
updateProgress();
