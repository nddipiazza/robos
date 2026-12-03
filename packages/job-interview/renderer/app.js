'use strict';

const get = id => document.getElementById(id);
const api = window.interview;
const transcript = get('transcript');
const stage = get('stage');
const answerInput = get('answer');
let id = 0;
let playing = false;
let preparing = false;
let active = false;
let started = false;
let completed = false;
let voiceMode = false;
let busy = false;
let recording = false;
let transcribing = 0;
let microphone;
let pending;
let queued = [];
let stream;
let catalog;
let selectedJob;
let postingRequest = 0;
let generating = false;

const speaker = new InterviewSpeaker({
  onMouth(level) {
    const mouth = get('mouth');
    mouth.style.opacity = Math.min(1, level * 2.4);
    mouth.style.transform = `scale(${0.8 + level * 0.2}, ${0.12 + level * 1.16})`;
  },
  onPlaying(value) { playing = value; refresh(); },
  onPreparing(value) { preparing = value; refresh(); },
  onError(error) { notice(error.message); },
});

function notice(message = '') {
  get('notice').textContent = message;
  get('notice').hidden = !message;
}

function refresh() {
  let label = 'Waiting to begin';
  let state = 'idle';
  if (completed) label = 'Interview complete';
  else if (generating) label = 'Preparing job posting…';
  else if (recording) { label = 'Listening to your answer'; state = 'listening'; }
  else if (transcribing) label = 'Transcribing…';
  else if (playing) { label = 'Interviewer speaking'; state = 'speaking'; }
  else if (preparing) label = 'Preparing voice…';
  else if (busy && active) label = started ? 'Interviewer thinking…' : 'Connecting interviewer…';
  else if (active && microphone?.enabled) { label = 'Listening'; state = 'listening'; }
  else if (active) label = 'Your turn';
  stage.dataset.state = state;
  if (get('voice-status').textContent !== label) get('voice-status').textContent = label;
  get('mic').textContent = microphone?.enabled ? 'Mute microphone' : 'Enable microphone';
  get('mic').setAttribute('aria-pressed', String(Boolean(microphone?.enabled)));
  get('mic').disabled = !active || !started;
  get('end').disabled = !active || !started || busy || recording || Boolean(transcribing);
  answerInput.disabled = !active || !started || busy || recording || Boolean(transcribing);
  get('send').disabled = answerInput.disabled || !answerInput.value.trim();
}

function appendLine(label, kind, text = '') {
  get('empty').hidden = true;
  const line = document.createElement('p');
  const name = document.createElement('strong');
  const content = document.createElement('span');
  line.className = `line ${kind}`;
  name.textContent = label;
  content.textContent = text;
  line.append(name, content);
  transcript.append(line);
  transcript.scrollTop = transcript.scrollHeight;
  return content;
}

function speakTranscriptTurn(state, label, kind, pieces, devil = false) {
  for (const piece of pieces) {
    const chunk = piece.slice(0, 900);
    if (!chunk) continue;
    speaker.say(chunk, devil, {
      onProgress(partial) {
        if (!partial) return;
        state.element ||= appendLine(label, kind);
        state.element.textContent = state.revealed ? `${state.revealed} ${partial}` : partial;
        transcript.scrollTop = transcript.scrollHeight;
      },
      onDone() {
        state.element ||= appendLine(label, kind);
        state.revealed = state.revealed ? `${state.revealed} ${chunk}` : chunk;
        state.element.textContent = state.revealed;
        transcript.scrollTop = transcript.scrollHeight;
      },
      onFallback() {
        state.element ||= appendLine(label, kind);
        state.revealed = state.fullText || (state.revealed ? `${state.revealed} ${chunk}` : chunk);
        state.element.textContent = state.revealed;
        transcript.scrollTop = transcript.scrollHeight;
      },
    });
  }
}

function readReply(text, final) {
  stream ||= { spoken: 0, muted: recording, element: null, revealed: '', fullText: '' };
  stream.fullText = text;
  if (!voiceMode) {
    stream.element ||= appendLine('Interviewer', 'interviewer');
    stream.element.textContent = text;
    transcript.scrollTop = transcript.scrollHeight;
    return;
  }
  if (stream.muted) return;
  const pieces = sentences(text, final);
  const remaining = pieces.slice(stream.spoken);
  stream.spoken = pieces.length;
  speakTranscriptTurn(stream, 'Interviewer', 'interviewer', remaining, false);
}

api.onRound(message => {
  if (message.id !== id || !active) return;
  if (message.type === 'delta') readReply(message.text, false);
  if (message.type === 'question') {
    started = true;
    if (message.stageLabel) get('stage-name').textContent = message.stageLabel;
    get('question-label').textContent = message.index ? `Question ${message.index} of 5` : 'Icebreaker';
    get('question-progress').value = Math.max(0, message.index - 1);
    readReply(message.text, true);
    refresh();
  }
  if (message.type === 'warning') {
    stage.dataset.face = 'devil';
    if (!voiceMode) {
      appendLine('Devil', 'warning', message.text);
    } else {
      speaker.stop();
      if (get('sound-effects').checked) speaker.devilCue(message.intensity);
      const devilTurn = { element: null, revealed: '', fullText: message.text };
      speakTranscriptTurn(devilTurn, 'Devil', 'warning', sentences(message.text, true), true);
    }
  }
  if (message.type === 'score') showScore(message);
});

function disableMic() {
  microphone?.close();
  microphone = null;
  recording = false;
  transcribing = 0;
  refresh();
}

async function enableMic() {
  let parts = [];
  const mic = new Microphone({
    isPlaying: () => playing || Boolean(speaker.cue),
    canStart: () => started && !busy && !(preparing && !playing),
    onStart() {
      if (!started) return;
      parts = [];
      recording = true;
      if (stream) stream.muted = true;
      speaker.stop();
      refresh();
    },
    onSegment(samples) {
      if (recording) parts.push(api.transcribe(samples).then(text => ({ text }), error => ({ error })));
    },
    async onStop() {
      if (!recording) return;
      recording = false;
      if (!parts.length) { drainAnswers(); refresh(); return; }
      transcribing++;
      refresh();
      const result = await Promise.all(parts);
      if (microphone !== mic || !active) return;
      transcribing--;
      const error = result.find(part => part.error)?.error;
      const text = result.map(part => part.text).filter(Boolean).join(' ').slice(0, 4000);
      if (error) {
        if (text) answerInput.value = text;
        notice('Microphone transcription failed. You can type or edit your answer and send it.');
      } else if (text) queued.push(text);
      drainAnswers();
      refresh();
    },
    onDisconnect() {
      if (microphone !== mic) return;
      disableMic();
      notice('The microphone disconnected. Re-enable it or type your answer.');
    },
  });
  microphone = mic;
  try {
    const [capture, result] = await Promise.allSettled([mic.open(), api.warmMic()]);
    if (microphone !== mic || !active) { mic.close(); return; }
    if (capture.status === 'rejected' || mic.context?.state !== 'running' || result.status === 'rejected') {
      throw new Error('Microphone or transcription setup failed.');
    }
    mic.enabled = true;
  } catch {
    if (microphone === mic) {
      disableMic();
      notice('The microphone could not start. Check microphone access or type your answer.');
    }
  }
  refresh();
}

async function begin(withVoice) {
  if (active || !selectedJob) return;
  const job = selectedJob;
  const current = ++id;
  active = true;
  busy = true;
  voiceMode = withVoice;
  get('setup').hidden = true;
  get('job-browser').hidden = true;
  get('launch-actions').hidden = true;
  get('reply').hidden = false;
  get('new-job').hidden = false;
  get('progress').hidden = false;
  get('end').disabled = true;
  notice();
  refresh();
  if (withVoice) {
    await speaker.open().catch(error => notice(error.message));
    if (current === id) void enableMic();
  }
  try {
    if (current !== id) return;
    pending = api.open({ id, jobId: job.id });
    await pending;
  } catch (error) {
    if (current !== id) return;
    active = false;
    started = false;
    disableMic();
    speaker.stop();
    get('setup').hidden = false;
    get('job-browser').hidden = false;
    get('launch-actions').hidden = false;
    get('reply').hidden = true;
    get('new-job').hidden = true;
    get('progress').hidden = true;
    notice(error.message);
  } finally {
    if (current === id) settle();
  }
}

function settle() {
  busy = false;
  pending = null;
  drainAnswers();
  refresh();
}

function drainAnswers() {
  if (active && !pending && !recording && !transcribing && queued.length) {
    const text = queued.join(' ').slice(0, 4000);
    queued = [];
    send(text);
  }
}

async function send(text) {
  if (!active || !started) return;
  if (pending || recording) {
    queued.push(text);
    return;
  }
  const current = id;
  notice();
  speaker.stop();
  stream = null;
  delete stage.dataset.face;
  appendLine('You', 'user', text);
  answerInput.value = '';
  busy = true;
  refresh();
  try {
    pending = api.answer(text);
    await pending;
  } catch (error) {
    if (current === id && active) {
      answerInput.value = text;
      notice(error.message);
    }
  } finally {
    if (current === id) settle();
  }
}

async function finish() {
  if (!active || busy) return;
  const current = id;
  speaker.stop();
  disableMic();
  busy = true;
  refresh();
  try {
    pending = api.finish();
    await pending;
  } catch (error) {
    if (current === id) notice(error.message);
  } finally {
    if (current === id) settle();
  }
}

function showScore(score) {
  active = false;
  completed = true;
  disableMic();
  speaker.stop();
  delete stage.dataset.face;
  get('question-label').textContent = 'Interview finished';
  get('question-progress').value = score.answered;
  get('end').hidden = true;
  get('conversation').hidden = true;
  get('results').hidden = false;
  get('total').textContent = score.total;
  get('score-source').textContent = score.source;
  get('feedback').textContent = voiceMode ? '' : score.feedback;
  get('dimensions').replaceChildren(...score.dimensions.map(({ label, value }) => {
    const row = document.createElement('div');
    const name = document.createElement('span');
    const points = document.createElement('span');
    row.className = 'dimension';
    name.textContent = label;
    points.textContent = `${value} / 25`;
    row.append(name, points);
    return row;
  }));
  if (voiceMode) {
    speaker.say(`You scored ${score.total} out of 100.`);
    const feedbackState = { revealed: '' };
    for (const sentence of sentences(score.feedback, true)) {
      speaker.say(sentence, false, {
        onProgress(partial) {
          get('feedback').textContent = feedbackState.revealed ? `${feedbackState.revealed} ${partial}` : partial;
        },
        onDone() {
          feedbackState.revealed = feedbackState.revealed ? `${feedbackState.revealed} ${sentence}` : sentence;
          get('feedback').textContent = feedbackState.revealed;
        },
        onFallback() {
          get('feedback').textContent = score.feedback;
        },
      });
    }
  }
  get('play-again').focus();
}

function renderPosting(posting) {
  selectedJob = posting;
  get('role').textContent = posting?.title || '';
  get('posting-heading').textContent = posting
    ? [posting.category, posting.specialty].filter(Boolean).join(' / ') : 'Choose a job';
  get('job-preview').hidden = !posting;
  for (const key of ['company', 'description', 'location']) get(key).textContent = posting?.[key] || '';
  get('duties').replaceChildren(...(posting?.duties || []).map(duty => {
    const item = document.createElement('li');
    item.textContent = duty;
    return item;
  }));
  get('start-voice').hidden = get('start-text').hidden = !posting;
  const generate = get('generate-job');
  generate.disabled = generating || !get('job-category').value;
  generate.className = posting ? 'quiet' : 'primary';
  generate.textContent = generating ? 'Creating posting…' : posting ? 'Create another job'
    : get('mode').value === 'agy' ? 'Generate job' : 'Pick practice job';
  get('empty').textContent = posting
    ? 'Read the posting and start when you’re ready.'
    : 'Choose a category to create a fictional job posting.';
  refresh();
}

function chooseStyle() {
  const category = get('job-category');
  const entries = catalog?.[get('interview-style').value] || [];
  category.replaceChildren(new Option('Select a category', ''), ...entries.map(({ id, name }) => new Option(name, id)));
  category.disabled = !entries.length;
  chooseCategory();
}

function chooseCategory() {
  const selected = catalog?.[get('interview-style').value].find(entry => entry.id === get('job-category').value);
  const specialty = get('job-specialty');
  const options = selected?.specialties || [];
  specialty.replaceChildren(new Option('Any specialty', ''), ...options.map(({ id, name }) => new Option(name, id)));
  specialty.hidden = specialty.labels[0].hidden = !options.length;
  clearPosting();
}

function clearPosting() {
  const hadPosting = selectedJob || generating;
  postingRequest++;
  generating = false;
  notice();
  renderPosting(null);
  if (hadPosting) api.reset().catch(error => notice(error.message));
}

async function generateJob() {
  const categoryId = get('job-category').value;
  if (!categoryId || generating || active) return;
  const current = ++postingRequest;
  generating = true;
  notice();
  renderPosting(null);
  try {
    const posting = await api.generate({
      style: get('interview-style').value, categoryId, specialtyId: get('job-specialty').value, mode: get('mode').value,
    });
    if (current !== postingRequest) return;
    generating = false;
    renderPosting(posting);
  } catch (error) {
    if (current !== postingRequest) return;
    generating = false;
    renderPosting(null);
    notice(error.message);
  }
}

async function browseJobs() {
  const current = ++id;
  active = started = completed = busy = false;
  queued = [];
  stream = pending = null;
  disableMic();
  speaker.stop();
  notice();
  delete stage.dataset.face;
  get('setup').hidden = get('conversation').hidden = get('end').hidden = false;
  get('job-browser').hidden = false;
  get('launch-actions').hidden = false;
  get('reply').hidden = true;
  get('new-job').hidden = true;
  get('progress').hidden = get('results').hidden = true;
  get('stage-name').textContent = 'Interviewer';
  get('question-label').textContent = 'Opening question';
  get('question-progress').value = 0;
  answerInput.value = '';
  const empty = get('empty');
  empty.hidden = false;
  transcript.replaceChildren(empty);
  postingRequest++;
  generating = false;
  renderPosting(null);
  try {
    await api.reset();
  } catch (error) {
    if (current === id) notice(error.message);
  }
  refresh();
  get('job-category').focus();
}

get('new-job').onclick = get('play-again').onclick = browseJobs;
get('interview-style').onchange = chooseStyle;
get('job-category').onchange = chooseCategory;
get('job-specialty').onchange = clearPosting;
get('generate-job').onclick = generateJob;
get('start-voice').onclick = () => begin(true);
get('start-text').onclick = () => begin(false);
get('end').onclick = finish;
get('mode').onchange = () => {
  get('mode-help').textContent = get('mode').value === 'agy'
    ? 'Requires a signed-in Antigravity CLI. Your answers are sent as text.'
    : 'Choose from prepared postings and get an on-device practice score.';
  clearPosting();
};
get('mic').onclick = async () => {
  if (microphone) disableMic();
  else {
    voiceMode = true;
    await speaker.open().catch(error => notice(error.message));
    if (active && !microphone) await enableMic();
  }
};
get('reply').onsubmit = event => {
  event.preventDefault();
  if (!get('send').disabled) send(answerInput.value.trim());
};
answerInput.oninput = refresh;
api.catalog().then(data => { catalog = data; chooseStyle(); }).catch(error => notice(error.message));
