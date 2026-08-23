# Dīwān on iOS — the architecture

*Written 2026-08-25. This is the contract; the code follows it.*

## The goal, stated once

Dīwān's purpose is that opening one surface is enough — every task from six
apps visible, actionable, and logged with full fidelity. On iOS the surface
extends below the app: **the lock screen must be enough for the common case.**
See the day, act on the next thing, log a set with real numbers — without
unlocking, and without ever compromising the stored detail.

## The one law

**The page computes, the phone presents, the store is never forked.**

There is exactly one implementation of the queue (diwan/js/tasks.js), one of
each app's write logic (each app's own store), one sync (Supabase records).
Native code never re-implements any of it. Everything native produces is
either *presentation* (activities, notifications) or an *intent* (a recorded
wish to tick something), and every intent is fulfilled by the web page's own
write path. This is why nothing can drift and no data can be lost to a
half-copy: there is no half-copy.

The single exception, held deliberately: the **native workout session** is the
live truth *during* a lift, because per-set logging with a wall-clock rest
timer must work with the phone locked and the webview asleep. It reconciles
into Compound's own store the moment the page is next awake, using identical
ids (`date|dayId` keys, same exercise ids — verified, the native split was
generated from the web's data.js).

## The surfaces, and what each is allowed to do

| Surface | Reads | Writes | Why it exists |
|---|---|---|---|
| Web Dīwān in WKWebView | everything (it IS the app) | everything, via each app's store | the one implementation |
| Native tab bar | route only | route only | native feel; kills the double chrome |
| Train tab (native) | its own session file | its own session file → reconciled to web | lifting with the phone locked |
| Day Live Activity | queue snapshot | TickQueue (intents) | the day, glanceable + actionable |
| Workout Live Activity | engine state | engine, directly (same process) | set logging from the lock screen |
| Local notifications | queue snapshot | TickQueue (action button) | task times, no server needed |
| HealthKit | the watch | → page → Compound's store | mornings without typing |

## Data flow, both directions

```
                    ┌────────────────────────────────────────┐
                    │  Web Dīwān (WKWebView)                 │
                    │  queue = tasks.js  ·  writes = write.js │
                    └───────┬───────────────────▲────────────┘
              queue snapshot│                   │ticks / health / sessions
                            ▼                   │
                    ┌───────────────────────────┴────────────┐
                    │  Native shell                          │
                    │  DayCoordinator → Day activity          │
                    │                 → local notifications   │
                    │  TickQueue  ← intents, notif actions    │
                    │  Health     ← HealthKit                 │
                    │  WorkoutEngine ←→ Workout activity      │
                    └────────────────────────────────────────┘
```

**Queue snapshot** (page → shell, on every build/tick): rows with
`key · label · ico · app · at · done · tickable · hash`. Drives the Day
activity and the notification schedule. Rebuilt-not-patched, so a ticked
task's reminder vanishes rather than firing as a ghost.

**TickQueue** (shell → page): an append-only list of task keys the user
marked done from the lock screen or a notification, held in UserDefaults.
Delivered to the page on load and on foreground; the page performs each via
`W.perform(task.action)` — the same code path as tapping the row — then ACKs
the keys, and only ACKed keys are removed. An intent the page cannot fulfil
(task gone, app unreachable) is dropped with its ACK, never retried forever.
Optimistic UI: the activity updates immediately; the truth catches up on next
foreground. The write is never faked natively — if the page never comes back,
the tick never happened, which is the correct failure.

**Sessions** (shell → page, on webview load/foreground): every native workout
session for the last 7 days, written into Compound's `pp:v1:sessions` under
its own key shape. Merge rule: per exercise, per set index — a `done` native
set overwrites; an empty native slot never erases a web-logged set. From
there Dīwān reads it and sync carries it to every device.

**Health** (shell → page): unchanged from v1 — wake fills Lever 01 only when
empty, ≥20 aerobic minutes tick Zone 2, `src:'watch'` on every value, full
payload stashed at `diwan.health`.

## The lock screen, specified

### Day activity (one per day, ended at date change)
- **Shows**: next task (emoji, label, app, time counting down), the one after,
  progress bar `done/total`.
- **Buttons**: `✓ Done` on the next task *iff* the snapshot marked it
  tickable. Runs `TickDayTaskIntent` (LiveActivityIntent → app process):
  appends to TickQueue, advances the activity to the following task
  optimistically. Untickable tasks (journal, protein, field log — things a
  checkbox would fake) show no button, by design: full control never means
  fake logging.
- **Tap anywhere**: opens the app on the Dīwān tab; the row's own deep link
  (`hash`) is applied, landing inside the exact task's app section.

### Workout activity
- Existing: log set, next/prev, skip/add rest, undo, finish.
- **New — numbers without a keyboard** (the lock screen has no text entry;
  steppers are the honest ceiling):
  - weight − / + in 2.5 kg steps, reps − / + in 1-rep steps, shown live in
    the activity (`pendingWeight/pendingReps`, seeded from last time's weight
    and the target's top rep).
  - `✓ Log` commits the displayed numbers through the same
    `logCurrentSet(weight:reps:)` the in-app buttons use. Full detail, zero
    compromise: the stored set is indistinguishable from one logged in-app.

### Notifications
- Category `DIWAN_TASK` with a **Done** action (background, no unlock) — same
  TickQueue path — and default tap = open at the task's deep link. Only
  tickable tasks get the action; the rest open the app.

## Native chrome (the double-UI fix)

The web page inside the app hides its own masthead and bottom nav
(`body.native`, styled in the web repo, class added when `DIWAN_NATIVE`).
One shared WKWebView instance; the native tab bar drives it by hash:

  **Today** `#/` · **Log** `#/log` · **Apps** `#/apps` · **Train** (native:
  Session / Split / History under one segmented control) · **Data** `#/data`

Five tabs, no duplicated navigation, native everything the finger touches.

## Failure modes, named

- *Page never loads (offline)* → Train tab fully works; Day activity shows
  the last snapshot until stale; ticks queue up.
- *Intent fires while app is dead* → iOS launches the app process in the
  background; TickQueue write is UserDefaults — safe at any time.
- *Same task ticked on lock screen and in web before delivery* → perform()
  reports "already done"; ACK removes it; nothing double-logs.
- *Native session and web session edited same day* → per-set merge, done-set
  precedence, no erasure.
- *Bridge JSON malformed* → every handler is try/caught; the page never dies
  of a bridge message.

## Not in this build, honestly

- Widgets (home screen) — same snapshot could feed them; next.
- Push-driven activity updates from the server (needs paid APNs + the
  Supabase sender growing a token type) — activities currently update when
  the app runs.
- Voice logging from the lock screen — iOS offers no path.
