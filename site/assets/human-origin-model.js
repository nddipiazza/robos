import { env, pipeline } from 'https://cdn.jsdelivr.net/npm/@huggingface/transformers@3.8.1/dist/transformers.min.js';

const model = 'onnx-community/Qwen2.5-0.5B-Instruct';
const revision = '22942cb7d7ba4cc81bb4673549ca4d4614469b5e';
let generator;
let downloadPercent;

env.allowLocalModels = false;
env.backends.onnx.wasm.numThreads = 1;

self.onmessage = async ({ data }) => {
  try {
    if (!generator) {
      self.postMessage({ status: 'Loading the on-device model…' });
      generator = await pipeline('text-generation', model, {
        revision,
        device: 'wasm',
        dtype: 'q8',
        progress_callback(progress) {
          if (progress.status === 'progress' && progress.file.endsWith('.onnx') && Number.isFinite(progress.progress)) {
            const percent = Math.floor(progress.progress / 10) * 10;
            if (percent !== downloadPercent) {
              downloadPercent = percent;
              self.postMessage({ status: `Downloading model… ${percent}%` });
            }
          }
        },
      });
    }

    self.postMessage({ status: 'Writing a suggestion…' });
    const prompt = generator.tokenizer.apply_chat_template([
      {
        role: 'system',
        content: 'You are an editor filling one specific gap. Reply with only the replacement text, without commentary, quotation marks around the whole answer, or a label. Follow the request using the neighboring draft as context. Keep the draft’s language and voice. Use the supplied facts and stay concise.',
      },
      {
        role: 'user',
        content: [
          'Draft excerpt (the brackets show the only part to replace):',
          `${data.before}⟦${data.selected}⟧${data.after}`,
          '',
          `My instructions for the replacement: ${data.request}`,
          'Write only the replacement.',
        ].join('\n'),
      },
    ], { tokenize: false, add_generation_prompt: true });

    const [result] = await generator(prompt, {
      max_new_tokens: 128,
      do_sample: false,
      return_full_text: false,
      add_special_tokens: false,
    });
    const suggestion = result.generated_text.trim().replace(/^My instructions for the replacement:\s*/i, '').trim();
    if (!suggestion) {
      self.postMessage({ error: 'The model returned an empty suggestion. Try a more specific request.' });
      return;
    }
    self.postMessage({ suggestion, model: 'Qwen2.5-0.5B-Instruct' });
  } catch {
    self.postMessage({ error: 'The local model could not load or generate a suggestion. Check your connection and available memory, then try again.' });
  }
};
