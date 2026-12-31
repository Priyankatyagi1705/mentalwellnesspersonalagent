# Companion's agent

Node 22, no packages. Listens on port 8080. State is one file in `data/`, started with sample data for a made-up person, Ria.

    node server.js          run it
    npm test                tests, with pretend services
    node test/demo.js       the judges' page with pretend services
    ./deploy.sh             put it on a Fly.io Sprite

Open `/` on a laptop to see "Inside Companion's mind".

## Connectors

There are no keys in this code. Fly's connectors hold them and add them to calls made from the Sprite. Everything works without them too, and the answers then say `local` or `sample`. The one exception is voice: without Deepgram, spoken notes are refused and typing still works.

1. Run `./deploy.sh` once so the Sprite `companion` exists.
2. In the Fly.io dashboard open your organization, then **Connectors**, then **Add connection**.
3. Add **Deepgram** (project key), **Pinecone** (API key) and **Anthropic** (API key). You paste the keys there, nowhere else.
4. On each one, set access: turn off "Allow all sprites", use the name prefix `companion`, and **Save**. Until you do, calls are refused.
5. Add **Box**: press its sign-in button, no key needed. `POST /copy` then saves a short summary there. The upload path is not in Fly's docs, so it tries the connector's example and then Box's own paths; not yet run live.
6. Optional, **Google Workspace**: needs your own Google OAuth client. The dashboard walks you through it. Press **Save** on its page after signing in.
7. Within 30 seconds `/health` shows them as `true`. No restart needed. To see what the Sprite can reach:
   `fly sprites exec -s companion -- sprite-env connectors list`

Docs: https://docs.fly.io/sprites/sprites-2/connectors and https://docs.fly.io/sprites/concepts/connectors

## Good to know

- Pinecone: makes a serverless index `companion-notes` in AWS us-east-1, the only Starter region. Note text goes to Pinecone to be embedded. Only ids and vectors are stored. `PINECONE_MIN` (0.35) is how alike notes must be; it has not been tuned on live scores.
- Google: Fly's connector goes through Google's MCP servers and its docs do not give the calendar path. The agent reads it from the connector's own example. If that example is for another app, `/health` says true but the plan uses the sample calendar. Copy the calendar path from the connector page into `GOOGLE_CALENDAR_PATH`. Only Ria's busy times are read.
- Shared chat: `POST /chat` takes a name and times. It refuses anything else, so no words arrive.
- Notes that sound like danger are not kept, matched or traced. A spoken one has already been to Deepgram to become words.
- The public URL has no sign-in. Limits: 60 writes a minute per address, 500 paid calls a day.
- Not included: sending messages. Ria sends them from her own phone.
