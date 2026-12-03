---
title: "Job Interview"
package: job-interview
category: games
component_type: app
permalink: /job-interview/
redirect_from:
  - /apps/job-interview/
icon: job-interview.svg
summary: "Practice job interviews with a conversational AI interviewer."
description: "Practice job interviews with a conversational AI interviewer."
---

Choose **Serious** or **Funny Party**, pick a job category, and generate a fictional posting. Choose an optional specialty such as **Education → K–12**, **Education → College**, **Arts → Music**, or **Arts → Movies**. Antigravity creates the job, employer, and interview scenarios. Use **Create another job** to get a fresh posting in the same category and specialty.

In **Serious**, Alex Morgan opens with small talk and then asks five job-specific questions. The debrief scores role fit, specific evidence, clarity, and judgment. In **Funny Party**, Alex treats an absurd job as real, builds on your answers, and uses setups such as pitches, surprise workplace crises, and callbacks. The party score rewards commitment to the role, originality, clarity, and improvisation. Try **Cleaning Services** for absurd jobs in the vein of elderly butthole lint cleaning.

Choose **Start voice interview** to speak naturally. The microphone sends each answer after a short pause, and you can talk over the interviewer to stop playback. You can also type, mute the microphone, or end the interview early. Use headphones if your speakers interfere with interruption detection.

Antigravity is the default interviewer. It uses the signed-in Antigravity CLI to generate postings, follow-up questions, and feedback. The first voice round downloads the English Whisper model and the Kokoro neural voice. Transcription and speech synthesis run locally, and microphone audio stays on your device. Antigravity receives the posting and the transcribed or typed answers. **Scripted practice** uses prepared postings in the same categories and gives an on-device practice estimate.

Deliberately heckling Alex can trigger a devil transformation and a comeback. Party improvisation is part of the game. In a voice interview, the transformation starts with an optional sound effect. When FFmpeg is installed, the devil voice combines a pitch shift, a lower second voice, and a short echo. Answer the pending question to continue.

On Windows, use Node.js 22 for a source install. Run `npm --prefix packages/job-interview ci` and `npm --prefix packages/job-interview start` from the repository root. For AI interviews, [install and sign in to the Antigravity CLI](https://antigravity.google/docs/cli/tutorial/).

The opening draws on published transcripts of hiring interviews. It uses a greeting, a brief exchange, and a transition into the role and interview format. [Human-recruiter transcript, Appendix F.1](https://static1.squarespace.com/static/66e10e7c28327b72e34d58eb/t/68d1fbce7f3c5538348d4192/1758591950689/5395709.pdf#page=69) · [Komter’s study of recorded job interviews](https://benjamins.com/catalog/pbns.15).
