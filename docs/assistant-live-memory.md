# Assistant memory and Live experiment

Debug only. Do not ship this experiment. It has no Preview or Release transport.

## What the camera can see

OpenAI’s [December 18 launch](https://openai.com/index/introducing-gpt-live-1-2/) shows the [pancake camera](https://images.ctfassets.net/kftzwdyauwt9/4osVKegR4nNkF1FddAabQr/168a49dd286d8ea36f1b4c1c82117901/chatgpt-live-video-pancake-mix-poster.png) in a rounded viewport with small corner controls. The [three-screen walkthrough](https://images.ctfassets.net/kftzwdyauwt9/61CA0V3ADvoQf4I4AAfsbs/ec73e2daac47d1b7a392acea548fca82/chatgpt-voice-screen-sharing.png) keeps the composer and puts sharing under plus. The [secondary countdown demo](https://www.aiformortals.co/blog/chatgpt-voice-mode-gpt-live-1-2) shows a different branded app. ChatGPT’s screen sharing and OS permissions are product features.

OFJ retains its own expanding plus menu and history gestures. The rounded viewfinder sits above the composer. Voice and camera have separate controls. Add angle captures a still for review. The review sheet permits edits and removal before a request enters the normal, synced conversation. Existing approvals stay in the transcript. Check VoiceOver, Dynamic Type, reduced motion and the compact keyboard layout on device before release.

## API evidence

- [GPT Live 1](https://developers.openai.com/api/docs/models/gpt-live-1) and [1.1](https://developers.openai.com/api/docs/models/gpt-live-1.1) offer full-duplex voice and delegation without video. 1.1 improved transcription and voice consistency. [Realtime 2](https://developers.openai.com/api/docs/models/gpt-realtime-2) supports discrete image input and direct tools. Its protocol differs from Live.
- [GPT Live 1.2](https://developers.openai.com/api/docs/models/gpt-live-1.2) supports text and audio in both directions plus video input. [WebRTC](https://developers.openai.com/api/docs/guides/voice-webrtc) negotiates H.264 alongside audio in the initial offer. A send-only transceiver lets the user add or stop video later. Samples can miss small labels and movement. Stopping the camera does not clear previous context.
- [Responses delegation](https://developers.openai.com/api/docs/guides/live-delegation) can forward up to eight sampled frames. Client delegation supplies an ID. It does not encapsulate a complete request or guarantee delivery of photos. We use explicit stills and review transcript deltas because the API has no final user-turn marker. Each reviewed request reuses the regular Assistant provider, all registered tools, validations, ledger and approval UI. Only the resulting short answer or a status goes back to Live. The Live voice model itself has no access to the local store.
- [Conversation limits](https://developers.openai.com/api/docs/guides/live-conversations) include 128k default context with rollover above 90%, 16,384 instruction tokens, up to 128 seed messages totaling 8,192 tokens and 500 tokens per append. Session history is unsuitable for permanent preferences. Active audio costs $0.05/min and video $0.07/min, plus backend usage. Project limits apply.

## Verification and open decisions

Run `node --test tools/live/relay.test.mjs` for offline relay checks. The simulator-only relay needs OPENAI_API_KEY and a random OFJ_LIVE_PAIRING value of at least 32 characters in its environment. Only the latter belongs in the simulator process. The loopback server accepts requests on port 37841. Do not expose it to a network. No session is created by running the test. Verify Live write access on a separately authorized project before paid testing.

In Assistant, Memory proposes a rule from the last regular user message on explicit request. Review scope and wording before saving. Matching is keyword based with global rules and exact normalized topic replacement. Forget removes a local rule, without rewriting past conversations or provider history. Review account changes during a pending request, prompt injection, provider data disclosure, independent usage accounting and deletion policy before release. The model receives instructions to omit unsupported nutrients. This is not a deterministic provenance check.

Live is a prototype. It still needs a trusted deployment design compatible with BYOK, account access, physical-device microphone, camera and interruption testing, end-to-end confirmation and cancellation checks, and privacy review. Verify audio output routing, background teardown, network loss, session finalization and real-device access before enabling it. No automatic model downgrade or capture in temporary chat.

## Two-angle package acceptance

Run `node --test tools/live/*.test.mjs` for the offline WebRTC control and relay contracts. The camera test executes the bundled JavaScript with simulated media tracks, no audio or project key. Each start and stop advances a capture generation. Buffered stills from earlier generations are ignored. Turning off the camera detaches the sender and adds a historical-context update while the microphone remains active.

AssistantLivePackageTests uses rendered package-front and ingredient-label images, a scripted model and the real ChatService approval continuation. It checks selected image bytes and order, prior conversation and app state, a journal write only after Allow, a single supported iron value and a subsequent voice request with no new images. It cannot establish that a real model reads the label correctly. Repeat with physical packaging and a Live-enabled account before rollout.
