# QA log

Baseline 3.0 tests passed on Linux, 12 tests. Baseline iOS release build passed.

P0 fixture restoration and P1 projection tests run through Swift Testing on Linux. Native SwiftData repository reopen and iPhone UI checks require an Apple runtime.

G-1 Projection persistence — NOT RUN (needs device).
G-2 Change workout — NOT RUN (needs device).
G-3 Extras — NOT RUN (needs device).
G-4 Muscle captions — NOT RUN (needs device).
G-5 Insights — NOT RUN (needs device).
G-6 Glossary — NOT RUN (needs device).
G-7 File formats — NOT RUN (needs device).
G-8 Calories — NOT RUN (needs device).
G-9 Google — NOT RUN (needs device).
G-10 AI providers — NOT RUN (needs device).
G-11 Chat — NOT RUN (needs device).
G-12 Apply — NOT RUN (needs device).
G-13 Regression — NOT RUN (needs device).

## Owner-deferred checks for 3.1

The owner explicitly requested implementation of all phases without running further checks and will perform their own checks after completion. No manual or live-account result is claimed. Release compilation is used to produce the IPA. Optional browser OAuth and streaming replies are not enabled; the primary device-code and complete-response flows are implemented.

**G-1 Projection persistence:** open Next four weeks → set start date 7 days ahead → choose "From step 1" → force-quit → reopen → both still set; list starts at step 1 on that date. Reset to today works. — **NOT RUN (needs device)**

**G-2 Change workout:** (a) Today → Change workout → pick Legs A → Today shows Legs A and "Changed from …". (b) Complete it → next workout is the successor of Legs A. (c) With an unfinished session the picker is disabled with the message. (d) Plan day +3 as Pull B → list re-flows; clear restores; closure day not changeable. — **NOT RUN (needs device)**

**G-3 Extras:** Pull day → Add exercise → search "hyper" → Hyperextension → log 2 sets → finish → History shows it tagged Extra → Insights volume includes it. Create a custom exercise with no muscles → cannot save. "Also add to program" on → appears in the next Pull day. — **NOT RUN (needs device)**

**G-4 Muscle captions:** visible in logger, Cycle, History, Add-exercise, Swap; "Set muscles" works on an exercise without data. — **NOT RUN (needs device)**

**G-5 Insights:** empty database shows empty states only; after logging two sessions of the same lift the Lift progress chart draws two points; deload bars distinguishable without color; Reduce Motion on → no animation; VoiceOver reads chart summaries. — **NOT RUN (needs device)**

**G-6 Glossary:** search "RIR"; info button on Set options opens the entry. — **NOT RUN (needs device)**

**G-7 File formats:** each tab shows an example; Copy and Share work; importing the shared History CSV example into a fresh install adds the sets; a broken CSV changes nothing. — **NOT RUN (needs device)**

**G-8 Calories:** add "Calories only" 500; add breakdown 30/50/10 → shows 410; edit, delete; set a target; past-day entry; Insights chart shows data. — **NOT RUN (needs device)**

**G-9 Google:** sign in via code; back up; sign out; sign in again; restore; turn on auto backup and finish a workout → "Last backup" time updates; airplane mode → readable error; revoke access in the Google account page → next backup shows sign-in-expired text. — **NOT RUN (needs device)**

**G-10 AI providers:** add Gemini, Claude, OpenAI with keys; fetch models shows a non-empty list; invalid key shows "The key was rejected."; manual model ID works; only one provider can be active; switching in chat changes the provider. — **NOT RUN (needs device)**

**G-11 Chat:** consent sheet appears once per provider; message sends and replies; Stop works; Retry after airplane mode; markdown renders; keyboard behaves; 30 messages scroll smoothly; relaunch keeps the conversation. — **NOT RUN (needs device)**

**G-12 Apply:** ask "Add hyperextensions to Pull A" → card appears → Review & apply → Pull A contains it in Cycle → Undo restores. With an active workout the Apply button explains why it is blocked. Prose-only advice shows "Make this applyable" and works. — **NOT RUN (needs device)**

**G-13 Regression:** restore the v3.0 backup; log a workout normally; finish early; deload; extra rest day; body metrics; exports; Google/AI settings absent of keys in exported files. — **NOT RUN (needs device)**
