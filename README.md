# Companion

Companion learns your hard hours and plans ahead for them.

Most apps help once the feeling hits. Companion looks at the evenings that went badly, shows why it thinks they did, and has a better one ready before the next comes around. You choose, and nothing is ever sent without you.

Built for the Fly.io Hack-mas hackathon by Priyanka Tyagi and Sunny.

## How it works
1. **Share one chat, your sleep, your calendar and short voice notes.** Chats are read on the phone from a WhatsApp export. Only message times leave the phone, never the words.
2. **It shows its working.** Late texts, short sleep, your own words and empty evenings line up on one night. You can say "Not quite".
3. **It plans on Thursday for Sunday.** Sunset time, songs, and a question to a friend that only you can send.
4. **It asks if it helped, and learns.** Every good evening becomes a star that never goes out.

## What runs where
| Part | Where | What it does |
|---|---|---|
| `app/` | iPhone, Expo and React Native | The living sky (Skia shader), Companion, voice recording, chat import, notification |
| `server/` | A Fly.io Sprite | The agent: finds the pattern, runs the plan, remembers what helped |
| Deepgram | Sprites connector | Turns a voice note into text |
| Pinecone | Sprites connector | Finds earlier notes about the same thing |
| Box | Sprites connector | Keeps a copy of what was learned |
| Claude | Sprites connector, optional | Words the plan's options |
| Open-Meteo | Public API | Cloud forecast for the sunset |

API keys live in Fly connectors. There are none in this repo. Opening the Sprite's URL in a browser shows the agent thinking, live.

## Run it
- **Agent:** `./deploy.command` on a Mac, or `server/deploy.sh`. Connector steps are in `server/README.md`.
- **App:** `./start.command`, then scan the code with an iPhone that has Expo Go.
- **Tests:** `cd server && npm test`

## Sample data
Sleep and calendar history are made-up samples for a person called Ria, and are labelled as samples in the app. If the agent can't be reached, the app uses sample answers and says so.

Companion is not medical care. If a note mentions danger, it isn't saved, and the app shows 988 and 911.
