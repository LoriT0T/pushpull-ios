# Push / Pull — iOS

Native companion to the [web app](https://github.com/LoriT0T/pushpull), built for one
thing the web cannot do: **Live Activities**. Set number, target reps and RIR, the
exercise picture, a rest countdown and working buttons — all on the Lock Screen and in
the Dynamic Island, with the phone locked and the app never opened.

## Status

⚠️ **Not yet compiled.** This was written against the iOS 17 SDK but Xcode was not
installed on the build machine, so it has been syntax-checked only. Expect to fix a
handful of compile errors on first build.

## Requirements

- **Xcode 15 or newer** (iOS 17 SDK — interactive Live Activity buttons need it)
- An iPhone on **iOS 17+**
- An Apple ID. A free one works; the app then expires after 7 days and needs a rebuild.
  An Apple Developer Program membership ($99/yr) extends that to a year.

## Build and install

```bash
open PushPull.xcodeproj
```

1. Select the **PushPull** target → *Signing & Capabilities* → set **Team** to your Apple ID.
2. Do the same for the **PushPullWidget** target.
3. If `com.musaed.pushpull` is taken, change the bundle ID on both targets — the widget's
   must stay a child of the app's (`<app-id>.WorkoutWidget`).
4. Plug in your iPhone, pick it as the run destination, and hit ⌘R.

On the phone: **Settings → Push/Pull → Live Activities → on**. (Also check
*Settings → Face ID & Passcode → Live Activities* is allowed when locked.)

## How the Lock Screen buttons work

Buttons in a Live Activity are `LiveActivityIntent`s (`Sources/Shared/WorkoutIntents.swift`).
Tapping one makes iOS launch the **app** in the background to run `perform()` — the phone
stays locked and nothing comes to the foreground. That intent drives `WorkoutEngine`,
which mutates the session, persists it, and pushes a new `ContentState` to the activity.

Because a tap can cold-start the app, `WorkoutEngine` rehydrates all state from disk in
`init`. Nothing lives only in memory.

The rest countdown uses `Text(timerInterval:countsDown:)`, so it ticks down on its own
without any push notifications or background wake-ups.

The widget never reads app storage directly — it only renders `ContentState`. That is
deliberate: it avoids needing an App Group entitlement, which keeps free-provisioning
builds working.

## Layout

```
project.yml                        XcodeGen spec — the project file is generated
tools/gen-data.mjs                 generates the Swift split data from the web app
Sources/Shared/                    compiled into BOTH app and widget
  GeneratedSplit.swift             generated — do not edit
  Model.swift                      Exercise / Slot / PlannedDay / sessions
  WorkoutEngine.swift              state, persistence, Live Activity control
  WorkoutAttributes.swift          the app ↔ Lock Screen contract
  WorkoutIntents.swift             the Lock Screen buttons
Sources/App/                       SwiftUI app: Today, Session, Split, Log
Sources/Widget/                    Lock Screen + Dynamic Island UI
Resources/Assets.xcassets          25 exercise images + app icon
```

## Regenerating

The split is defined once, in the **web app's** `js/data.js`. To pull changes across:

```bash
node tools/gen-data.mjs
```

That rewrites `Sources/Shared/GeneratedSplit.swift`. It expects the web repo checked out
next to this one at `../pushpull`.

After editing `project.yml` or adding files:

```bash
xcodegen generate
```

## Scope

This build covers the workout: today's session, the full split, set logging, rest timers,
supersets, block rotation and the Live Activity. Progression charts and the fuel/protein
tracker are still web-only for now.
