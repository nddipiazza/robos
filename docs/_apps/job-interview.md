---
title: "Job Interview"
package: job-interview
category: games
icon: job-interview.svg
summary: "Practice job interviews with a conversational AI interviewer."
description: "Practice job interviews with a conversational AI interviewer."
---

Job Interview deals you a fictional job posting. Read the description and meet Alex Morgan, the hiring manager. After a brief exchange to get acquainted, Alex explains the format and asks five scored questions. The debrief scores role fit, specific evidence, clarity, and judgment out of 25 points each.

Choose **Start voice interview** to speak naturally. The microphone sends each answer after a short pause, and you can talk over the interviewer to stop playback. You can also type, mute the microphone, or end the interview early. Use headphones if your speakers interfere with interruption detection.

Antigravity is the default interviewer. It uses the signed-in Antigravity CLI for follow-up questions and feedback. The first voice round downloads the English Whisper model and the Kokoro neural voice. Transcription and speech synthesis run locally, and microphone audio stays on your device. Antigravity receives the posting and the transcribed or typed answers. **Scripted practice** uses prepared questions and gives an on-device practice estimate.

Attempts to derail the interview can trigger the devil interviewer. When FFmpeg is installed, the devil voice combines a pitch shift, a lower second voice, and a short echo. After the warning, answer the same question to continue.

Run the desktop app from a checkout with `npm --prefix packages/job-interview install` and `npm --prefix packages/job-interview start`. For AI interviews, [install and sign in to the Antigravity CLI](https://antigravity.google/docs/cli/tutorial/).

The opening draws on published transcripts of hiring interviews. It uses a greeting, a brief exchange, and a transition into the role and interview format. [Human-recruiter transcript, Appendix F.1](https://static1.squarespace.com/static/66e10e7c28327b72e34d58eb/t/68d1fbce7f3c5538348d4192/1758591950689/5395709.pdf#page=69) · [Komter’s study of recorded job interviews](https://benjamins.com/catalog/pbns.15).
