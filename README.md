# Companion

**The friend who's up at 2 AM.**

Companion is a personal agent that knows what's going on in your life, so you never have to explain it from the start. It's there to just listen, or to help you through it, any day and any hour. And when it sees a hard evening coming, it gets ready before you do.

Built for the Fly.io [Hack-mas](https://fly.io/hackmas/) 2026 by Priyanka Tyagi and Sunny.

![Companion's screens](docs/mockups/app-screens.png)

**[Watch the demo (3 minutes)](docs/video/companion-demo.mp4)**, recorded in the real app with the live agent.

## What it does
1. **You choose what it reads.** The chats you pick, your sleep, journal, calendar, notes, music and places. Nothing is on until you turn it on.
2. **It finds the pattern and shows its work.** "Sunday evenings look like your hardest time", with the dates and facts behind it. You can say "Not quite".
3. **It reaches out only when it matters.** No daily reminders. When signs line up, like your ex coming up in a group chat while your heart is racing, it says "I'm here if you want me" and tells you what it noticed.
4. **It listens first, then offers something small.** A good day in your own words, ten minutes outside, a hello to a friend. It asks what helped and suggests that first next time.
5. **It plans around the hard evening.** A walk timed to the sunset, dinner, a call with a friend. Pick any, or none.
6. **It asks first.** Nothing is sent without a yes, and it never claims a friend is free. It asks them.
7. **It forgets when you say so.** You can delete anything it knows.

### How it avoids false alarms
- One sign alone is never enough. It takes two, and a fast heart on a walk doesn't count.
- At night it never wakes anyone. It speaks only to someone who is already up and typing.
- At most once a day, with no names or feelings on the lock screen.
- "Not this time" makes it back off: after one tap that sign needs more company, after two it stops counting.

The rules are in [`Notice.swift`](ios/Companion/Core/Notice.swift).

If someone sounds in danger, it stops everything else and shows real people to call. Companion is not medical care. In the US, call or text 988 if you need support, or 911 if you are in danger.

## How it works
```
iPhone app (SwiftUI)  ->  agent on a Fly.io Sprite  ->  Sprites connectors  ->  partner services
```
- **The agent** works through 14 small tools, such as `find_late_messages`, `sleep_by_night`, `compare_weekdays`, `get_sky` and `draft_message`. A model chooses and judges. Plain code then checks each fact, quote and time, and sends mistakes back.
- **It works while you don't.** A daily Sprites automation wakes the Sprite and prepares options up to three days ahead.
- **Keys stay off the Sprite.** Partner services are called through Sprites connectors.
- **It still works without a model.** Built-in rules take over, with the same data and the same checks.
- **Watch it think.** `/live` on the Sprite is a private page that shows the agent's steps as they happen.

## Partner services
| Service | What it does here | Status |
|---|---|---|
| Fly.io Sprites | Runs the agent, its memory and the daily automation | Live |
| Deepgram | Hears you and speaks back | Live, through a connector |
| OpenRouter | The thinking model | Live, through a connector |
| Pinecone | Finds past moments that felt like this one | Live, through a connector |
| Box | Keeps your own copy, only if you say yes | Live, through a connector |
| WorkOS | Sign-in | Agent side only, not in the app |
| Open-Meteo | Sunset time and clouds | Live, no key needed |

## Run it
- **App:** open `ios/Companion.xcodeproj` in Xcode and run it on an iPhone simulator. Without an agent address, it plays recorded sample answers and says so.
- **Agent tests:** `cd agent && npm test` (Node 22 or newer).
- **Your own agent:** `ORG=your-org SPRITE=your-sprite ./agent/deploy.sh`

## What is pretend in the demo
Riya, Sam, Maya and their messages are made up. Maya's reply is simulated and marked "Demo reply", and no real text goes out. "Skip to Sunday" jumps ahead so you can see the whole week.

The 2 AM moment is also sample data: the group message and the heart rate are made up, and the app runs its real rules on them. iPhones don't let an app watch WhatsApp or iMessage as messages arrive, and reading heart rate from Apple Health isn't built yet.

## Folders
| Folder | What it is |
|---|---|
| `ios/` | The iPhone app. Every scene and character is drawn in code. |
| `agent/` | The agent that runs on the Sprite. |
| `docs/` | `CONTRACT.md` is what the app and agent say to each other. Also the demo video, plus early mockups and a concept video from before the app looked like this. |
| `tools/` | Builds a Mac preview without Xcode, runs the app checks, takes screenshots. |
