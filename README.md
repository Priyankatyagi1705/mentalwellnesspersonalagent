# Companion

Companion learns when your hard moments usually hit, and gets ahead of them. Before the bad evening arrives, it has already set up something that helps, made for you and for that day.

Built for the Fly.io Hack-mas hackathon by Priyanka Tyagi and Sunny.

This is the `priyanka` branch. The app and its agent work together today. We are still testing and connecting partner services.

## What is here
| Folder | What it is |
|---|---|
| `ios/` | The iPhone app, native SwiftUI. Every scene and character is drawn in code. |
| `agent/` | The agent that runs on a Fly.io Sprite: a model that uses tools to find the pattern and prepare options. |
| `docs/CONTRACT.md` | What the app and the agent say to each other. |
| `tools/` | Builds a Mac preview of the app without Xcode, and takes screenshots. |
| `docs/mockups/` | `app-screens.png` shows the app as it is now. `early/` holds our first mockups, before the design changed. |
| `docs/video/` | The concept video (2 min 45 s), made before the app. The real app looks different. |

![Companion's screens](docs/mockups/app-screens.png)

## Run it
- iPhone Simulator: open `ios/Companion.xcodeproj` in Xcode.
- Mac preview: `tools/mac-build.sh build/mac`, then `build/mac/Companion`.

Without an agent address the app plays recorded sample answers and says so. Riya, Sam and Maya are made up.

Companion is not medical care. In the US, call or text 988 if you need support, or 911 if you are in danger.
