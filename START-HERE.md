# Start here

This folder is everything Claude Code needs to build the app.

1. Unzip it somewhere simple, such as `C:\Projects\scan-app`.
2. Create a free GitHub account if you don't have one, and install Git and the GitHub CLI (`gh`). Claude Code can walk you through both.
3. Install Sideloadly on your PC, plus iTunes from Apple's website (Sideloadly needs Apple's phone drivers).
4. Open the folder in Claude Code and paste the first prompt below.

To see the design, double-click `prototype/index.html`. It works offline.

## First prompt

```text
Read CLAUDE.md, then docs/BUILD-PLAN.md, docs/TECH-NOTES.md and docs/DESIGN.md. Open prototype/index.html and look through screens/.

Then do Phase 0 only: the device test app and the cloud build. I'm on Windows with no Mac, and my phone is an iPhone 17 Pro. Before you write code, ask me for my iOS version and whether my GitHub repository should be public or private, and check gh is signed in.

When the build is ready, give me the .ipa and tell me exactly what to click to install it. I'll run each test and paste the log back to you. Don't start Phase 1 until we've read that log together.
```

## Second prompt, after you paste the test log

```text
Here is the log from my phone: [paste]

Compare it with the decision table in docs/BUILD-PLAN.md, tell me in plain words which path we're taking and why, and update the "Decisions" section of CLAUDE.md. Then plan Phase 1 and show me the plan before building.
```

## What only you can do

- Sign in to GitHub and to Sideloadly. Never paste a password into Claude Code. A separate Apple account just for sideloading is a sensible precaution.
- Turn on Developer Mode on the phone: Settings > Privacy & Security > Developer Mode. It may only appear after the first install attempt.
- Trust your own account after the first install: Settings > General > VPN & Device Management.
- Walk around things with the phone. No simulator can test LiDAR.

With a free Apple account, the app stops opening after 7 days until you reinstall it.
