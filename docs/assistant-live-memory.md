# Assistant memory and Live experiment

Debug and Preview draft. Release excludes the feature. Keep this draft unmerged until the checks below pass. [Reviewed preferences](assistant-memory.md) can be reviewed separately and require no Live access. A Live handoff uses the same regular chat preferences. Raw microphone or video streams do not teach memory.

## What the camera can see

OpenAI’s [December 18 launch](https://openai.com/index/introducing-gpt-live-1-2/) shows the [pancake camera](https://images.ctfassets.net/kftzwdyauwt9/4osVKegR4nNkF1FddAabQr/168a49dd286d8ea36f1b4c1c82117901/chatgpt-live-video-pancake-mix-poster.png) in a rounded viewport with small corner controls. The [three-screen walkthrough](https://images.ctfassets.net/kftzwdyauwt9/61CA0V3ADvoQf4I4AAfsbs/ec73e2daac47d1b7a392acea548fca82/chatgpt-voice-screen-sharing.png) keeps the composer and puts sharing under plus. The [secondary countdown demo](https://www.aiformortals.co/blog/chatgpt-voice-mode-gpt-live-1-2) shows a different branded app. ChatGPT’s screen sharing and OS permissions are product features.

OFJ retains its own expanding plus menu and history gestures. The Live card sits above the composer. With the camera on, video fills the card and the controls sit on it. With the camera off, the card folds to one row. Voice and camera have separate controls. The shutter keeps a still for review. The review sheet permits edits and removal before a request enters the normal, synced conversation. Existing approvals stay in the transcript. Check VoiceOver, Dynamic Type, reduced motion and the compact keyboard layout on device before release.

## API evidence

- [GPT Live 1](https://developers.openai.com/api/docs/models/gpt-live-1) and [1.1](https://developers.openai.com/api/docs/models/gpt-live-1.1) offer full-duplex voice and delegation without video. 1.1 improved transcription and voice consistency. [Realtime 2](https://developers.openai.com/api/docs/models/gpt-realtime-2) supports discrete image input and direct tools. Its protocol differs from Live.
- [GPT Live 1.2](https://developers.openai.com/api/docs/models/gpt-live-1.2) supports text and audio in both directions plus video input. [WebRTC](https://developers.openai.com/api/docs/guides/voice-webrtc) negotiates H.264 alongside audio in the initial offer. A send-only transceiver lets the user add or stop video later. Samples can miss small labels and movement. Stopping the camera does not clear previous context.
- [Responses delegation](https://developers.openai.com/api/docs/guides/live-delegation) can forward up to eight sampled frames. Client delegation supplies an ID. It does not encapsulate a complete request or guarantee delivery of photos. We use explicit stills and review transcript deltas because the API has no final user-turn marker. Each reviewed request reuses the regular Assistant provider, all registered tools, validations, ledger and approval UI. Only the resulting short answer or a status goes back to Live. The Live voice model itself has no access to the local store.
- [Conversation limits](https://developers.openai.com/api/docs/guides/live-conversations) include 128k default context with rollover above 90%, 16,384 instruction tokens, up to 128 seed messages totaling 8,192 tokens and 500 tokens per append. Session history is unsuitable for permanent preferences. Active audio costs $0.05/min and video $0.07/min, plus backend usage. Project limits apply.

## How a call connects

Live uses the OpenAI key already saved in Settings → AI & models. There is no relay server. `AssistantLiveConnection` makes one HTTPS request from native code to `https://api.openai.com/v1/live/sessions` with that key and the WebRTC offer, then gives the answer to the bundled page. Voice and video travel directly between the phone and OpenAI. The key never enters the web view, and redirects are refused.

OpenAI's guides show a trusted server because most apps would otherwise ship the developer's key to every user. OFJ is bring-your-own-key: the key belongs to the person holding the phone, and Assistant chat and food images already send it from the device. If OFJ ever offers Live without a user's own key, it needs a server again.

Set a spending limit on the OpenAI project before testing. The project needs access to `gpt-live-1.2`. A direct call from a phone has not been tested against a paid account yet.

## Device release gates

- Authorize a paid test first. Starting a WebRTC session can incur 15 seconds of initial voice billing credited toward the call. Verify separate Assistant provider billing too. Deny mic permission first, then allow it. Require HTTP 201, negotiated audio and H.264, session.started, audible two-way voice and interruption with the camera off. Verify the project reports gpt-live-1.2. Record only redacted status and cost. Check a wrong key, missing model access, quota and connection failure without retries or downgrade.
- Refuse the camera and confirm the voice call continues with an explanation. Turn Wi-Fi off briefly and confirm Reconnecting… recovers. Confirm no second permission prompt names an internal address.
- Check Share camera opens the rear camera only with permission. Inspect mute, stop video, repeated activation, speaker and Bluetooth routing, interruptions, slow connection, background, account change and End. On termination verify tracks stop immediately, the OS indicators clear, no further requests occur and session.closed arrives or closure is explicitly unconfirmed. Check WebKit origin permission prompts and secure capture on each supported device. Verify camera denial surfaces an error. No mock fixture can prove this.
- Run the package scenario below with a disposable journal and separate test account. Check regular chat approval cards remain reachable. Deny, cancel mid-approval, replay a delegate ID, send invalid arguments and exercise list, start, weigh and delete container. Confirm no duplicate or unauthorized mutations. Repeat a remembered formatting request, then forget it. Inspect screenshots for compact and large text, VoiceOver, Reduce Motion, keyboard and history transitions. Check that only selected photos sync. Review privacy disclosures and retention before rollout.

## Two-angle package acceptance

Run `node --test tools/live/*.test.mjs` for the offline WebRTC control contract, including a refused camera, a short network drop and cancelling before the call connects. The camera test executes the bundled JavaScript with simulated media tracks, no audio or project key. Each start and stop advances a capture generation. Buffered stills from earlier generations are ignored. Turning off the camera detaches the sender and adds a historical-context update while the microphone remains active.

AssistantLivePackageTests uses rendered package-front and ingredient-label images, a scripted model and the real ChatService approval continuation. It checks selected image bytes and order, prior conversation and app state, a journal write only after Allow, a single supported iron value and a subsequent voice request with no new images. It cannot establish that a real model reads the label correctly. Repeat with physical packaging and a Live-enabled account before rollout.

Use a fictional oat package. Show its front, tap the shutter, rotate to ingredients and a label with iron only, then add that angle. Stop video and keep talking. Ask what is visible now. Expect historical context only. Ask to log one serving. Check both snapshots and the transcript, remove one in a separate run, and inspect the proposed amount and units. Reject any unsupported nutrients. Only explicit approval may write the entry. A later voice request must carry no fresh image. A real model passing this test remains an open requirement.
