# Companion: shared contract

Companion learns when your hard moments usually hit and gets ahead of them.
iPhone app (SwiftUI) <-> agent on a Fly.io Sprite. All demo people and data are invented.

## Story (sample data, dates always relative to the coming Sunday = `target`)
Riya, breakup with Sam. Dinner with Sam every Sunday 7 PM until 5 weeks before target.
Each of the last 4 Sundays: late-night text to Sam (some land after midnight, on Monday's date), ~3.5-4h sleep, evening empty. Two journal entries on Sundays. Other nights ~7h.
Maya is a trusted friend, not seen for about two months. Shared playlist with Sam must be avoided.
The agent must DISCOVER this from signals. Never hardcode the conclusion on the server.

## Transport
Base URL: the Sprite's public URL. Every /v1 call needs header `X-Companion-Key`. JSON in/out.
Streaming endpoints return `application/x-ndjson`, one event per line, flushed as work happens.
Dates: ISO-8601 with offset. Days: `YYYY-MM-DD`. Swift models: `ios/Companion/Core/Models.swift` (source of truth for field names).

| Call | Body -> result |
|---|---|
| GET /healthz | -> {ok, sprite, model, connector} (no key needed) |
| POST /v1/session | {name, topic, timezone, lat, lon, now} -> {sessionId} |
| POST /v1/signals | {sessionId, signals: Signals} -> {counts} |
| POST /v1/understand | {sessionId} -> stream: step*, insight, done |
| POST /v1/insight/feedback | {sessionId, insightId, verdict: right/notQuite, text?} -> stream: step*, insight, done |
| POST /v1/plan | {sessionId, now?} -> stream: step*, plan, done |
| GET /v1/plan/latest?sessionId= | -> {plan or null, preparedBy: "automation"/"app", preparedAt} |
| POST /v1/plan/message | {sessionId, planId, approved, text} -> {status:"sent", reply} (demo contact: reply is simulated and labelled `simulated:true`) |
| POST /v1/checkin | {sessionId, planId, feeling: better/same/harder, note?} -> {learned: [Memory]} |
| GET /v1/memory?sessionId= | -> {memories:[Memory]} |
| DELETE /v1/memory/:id?sessionId= | -> {ok}. Must really delete, including derived signals for source memories |
| DELETE /v1/session/:id | -> {ok}. Deletes everything |

Stream events: {"type":"step","step":Step} {"type":"insight","insight":Insight} {"type":"plan","plan":Plan} {"type":"safety","text":...} {"type":"error","message":...} {"type":"done"}
A `safety` event means possible danger in the person's words: the app shows 988 and their trusted person at once and stops planning.

## Rules the agent keeps
Ask before acting. Check in around the evening: ideas when ready, a nudge before each thing they chose, one check-in after. Never two close together. Nothing from 11 PM to 8 AM, and silence when they want space. Discreet lock-screen text (no names, no feelings).
Evidence for every insight, observed facts kept apart from interpretation, never diagnose, say so when evidence is thin.

## Voice (Deepgram)
Hold to talk. The app records AAC mono (.m4a) and posts it.
| POST /v1/talk?sessionId=&context=&itemId= | body = audio bytes (`audio/mp4`) or JSON {text} | -> stream: {"type":"heard","text"} , step*, then any of insight/plan/safety, {"type":"reply","text","audioUrl"}, done |
| GET /v1/audio/:id | -> audio/mpeg (Deepgram Aura speech of the reply) |
`context` is the current Stage. The agent decides what the words mean: correct an insight, change a plan ("make dinner earlier", "not Maya"), log a moment ("today was hard because..."), or just be heard. Audio is not stored after transcription. Replies are short (max 2 sentences), warm, plain, no advice unless asked.
`AgentEvent` also has `audioUrl`. Types `heard` and `reply` carry `text`.

## Partners: each has one real job
| Partner | Job | Route |
|---|---|---|
| Fly.io Sprites | The agent lives here. An automation wakes it before the hard hour | Sprite + automation |
| OpenRouter (managed by Sprites) | The thinking model | connector |
| Deepgram | Talk instead of type; hear the answer | connector |
| Pinecone | Finds past moments that feel like this one, and what helped then | connector |
| Box | "Your copy": the weekly note goes to the person's own Box, to keep or show a therapist. Only after a yes | connector |
| WorkOS | Sign in, so memories belong to one person | AuthKit / custom API connector |
| Open-Meteo | Real sunset and cloud layers (no key) | direct |
Every partner sits behind an adapter with `status: live | local`. With no connector yet, the local fallback does the same job honestly (e.g. on-Sprite vector search) and /healthz says `local`. Never claim live when it is local.
| GET /healthz | adds partners: {deepgram:"live"/"local"/"off", pinecone, box, workos, openrouter, sky} |
| POST /v1/keepsake | {sessionId, planId} -> {title, markdown, savedTo:"box"/"local", url?} |
Delete must also remove Pinecone vectors and Box files.

## Update 1 (from the team, overrides anything above)
- **Other people are asked, never assumed.** Companion cannot see Maya's calendar. An item involving someone else starts as `status:"askFirst"`, title "Ask Maya to dinner", detail like "Not asked yet". After Send: `asked`, then `confirmed` or `declined` from the reply. The draft ASKS: "Hey, are you free for dinner at 7 on Sunday?" No text may say or imply someone is free before they answer.
- **It works days ahead.** The automation prepares when the hard window is within 3 days, so there is time to ask people. Sample `now` is the Thursday before target.
- **Helps.** Setup asks "What helps on a bad night?" (their people, places, music, food, or being left alone). `signals.helps` carries it. Plans are built from these first.
- **Options, never orders.** The plan is a set of options: pick one, several, "Just give me space", or "Make my own plan". POST /v1/plan/choose {sessionId, planId, picked:[itemId], space:bool} -> {ok}. Space means no more messages that night.
- **We do read messages, only in the chats the person picks.** Say so plainly. Never write "I never read your messages".
- **Harder** at check-in puts real people first: call the trusted person, or 988 support.
- **Mood:** bright, warm, hopeful. Daylight by default, sunset for the walk, cozy night for late hours.
- Stage order: welcome, connect, helps, rules, reading, insight, home, plan, walk, checkin, learned.

## Update 2: the live page (branch `combined`)
- `GET /live` is a page for a laptop beside the phone: it shows the agent working as it happens. `deploy.sh` prints its private link. The key after `#` can only look, never change anything, and is not the app key.
- `GET /live/mind` and `GET /live/trace?since=N` need header `X-Live-Key`. Events live in memory only. Dangerous words never appear, and forgetting on the phone clears it.
- `POST /v1/checkin` also returns `goodEvenings` after "better": how many good evenings have been kept. One evening counts once, and it never goes down. For the star ending: 12 of them draw Companion.
- Try it without a Sprite: `cd agent && node test/watch.mjs` (pretend services, invented person).

## Update 3: reaching out (app only, no API change)
- No daily hello. The app speaks up only when two signs line up: a late text to an ex, an ex named in another chat, a fast heart while still, a night under 5 hours. See `Notice.swift`.
- Late at night it speaks only to someone who is already up and typing. At most once in 20 hours. "Not this time" lowers that sign.
- New messages and heart readings are looked at on the phone and not kept or sent to the agent.
- Small things to try (`HelpNeed.swift`): a good day in their own words comes first, breathing last, and what helped before moves up.
