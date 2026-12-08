---
name: reinstall-ipad
description: Renew or reinstall Dephx Notes on the owner's iPad, which was installed with a free Apple Account and stops opening every 7 days. Use when asked to reinstall, renew or refresh the app on the iPad, when the app says it is no longer available, to check when the install expires, or to turn the automatic daily renewal on or off.
---

# Reinstall Dephx Notes on the iPad

Apps installed with a free Apple Account stop opening 7 days after they were signed. The
person's notes are never affected: they are plain files in their notes folder. Renewing
means building the app again with a fresh 7-day signing profile and installing it over the
old one. Everything is done by `reinstall.sh` in this folder; you only run it and report.

## Commands

Run these from anywhere; they find the project themselves.

| What the person wants | Run |
|---|---|
| Renew or reinstall now | `skills/reinstall-ipad/reinstall.sh now` |
| When does it expire? Is the schedule on? | `skills/reinstall-ipad/reinstall.sh status` |
| Renew automatically | `skills/reinstall-ipad/reinstall.sh schedule-on` |
| Stop renewing automatically | `skills/reinstall-ipad/reinstall.sh schedule-off` |

`now` takes a few minutes (it builds the app). Run it in the background if your tools time
out sooner, and read the log afterwards.

Installing replaces the app, and iPadOS closes it instantly if it is open: to the person it
looks like a crash, and the last second or two of writing may not be saved. Before `now`,
ask them to finish what they are writing, and never run it repeatedly to test something.

## One-time setup (skip if `config.local` exists in this folder)

1. Needs a Mac with Xcode (signed in to the Apple Account under Xcode > Settings > Accounts)
   and XcodeGen (`brew install xcodegen`).
2. Copy `config.example` to `config.local` and set `TEAM_ID`. To find the team ID:

   ```bash
   security find-certificate -a -c "Apple Development" -p | openssl x509 -noout -subject
   ```

   It is the 10 characters after `OU=`.
3. The iPad must have been connected to this Mac by cable at least once, unlocked, with
   **Trust** tapped and **Developer Mode** on (Settings > Privacy & Security). After that it
   also works over Wi-Fi while both are on the same network.

## How the schedule behaves

The person asked that nothing run in the background without them knowing, so keep to this:

- It is off until someone runs `schedule-on`, and `schedule-off` removes it completely.
- Once a day (at `SCHEDULE_HOUR`, or when the Mac next wakes) it checks how long the install
  has left and does nothing until 3 days or fewer remain. That is a renewal about every 4
  days.
- If Dephx Notes is open on the iPad, it waits for the next day instead of closing it, until
  less than a day is left.
- Every renewal shows a Mac notification saying until when the app will open. Every failed
  attempt shows one saying why and when the app will stop opening.
- If the project folder is moved or deleted, the job removes itself.
- Never turn the schedule on unless the person asked for it, and always tell them it is on
  and how to turn it off.

## What to tell the person

After `now`: the date and time the app now opens until (the last log line says it), or the
plain reason it failed and what they need to do. After `status`: read them its output.

## When it fails

| The log says | What to do |
|---|---|
| no paired iPad found | Ask them to connect the iPad by cable, unlock it and tap Trust, then run `now` again. |
| could not install | The iPad is locked, asleep or on another network. Ask them to unlock it, then run `now` again. |
| the build failed | Usually the Apple Account is signed out of Xcode. Ask them to open Xcode > Settings > Accounts and sign in. Never type their password yourself. |
| TEAM_ID is not set | Do the one-time setup above. |
| On the iPad: "Untrusted Developer" | Only after a brand-new install: Settings > General > VPN & Device Management, tap the developer, tap Trust. |

## Rules

- Never type or ask for the person's Apple Account password; they sign in themselves.
- Do not edit the app's code or `config.local` to make a renewal work; report the failure.
- It installs the last commit of `BRANCH` (default `main`), never uncommitted work.
- Log: `~/Library/Logs/DephxNotes-reinstall.log`.
