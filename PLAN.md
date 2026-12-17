# Huddle Helper: plan

A small Mac app that helps you follow a fast call. It shows live captions, answers the questions the other person asks (as a senior front-end engineer, using notes about your own repos when a question is about them), and writes a summary when the call ends.

Decided in the interview on 2026-11-17. Change a decision here first, then in the code.

## Decisions

| Area | Decision |
|---|---|
| Features | Live captions, an **Explain** button, and an end-of-call summary. No replay, no auto-start. |
| Audio | **Them** = everything the Mac plays (the copy of the sound going to your AirPods). **Me** = the AirPods mic. You keep hearing the call as normal. |
| Start/stop | Manual: a menu bar item, a panel button, and a global shortcut. |
| Window | A menu bar app (no Dock icon, no window at launch). Its menu opens a small floating panel that stays on top of other windows; closing the panel only hides it, and Quit is in the menu. |
| Explain | Claude answers the latest question, or one you type. (v1 explained the call from a code repo; that was removed, see "Changes".) |
| Jargon | Captions stay raw. Claude fixes misheard technical terms when it answers or summarises. |
| Claude | Your subscription through the `claude -p` CLI, model **Sonnet**. No API key. |
| Summary | Questions asked, topics to revise, open points. |
| Saving | One markdown file per call in `~/Documents/huddle-notes/`, named `YYYY-MM-DD HHmmss.md` (IST start time): IST times, transcript, explanations, summary. Audio is never written to disk. |
| Stack | A native Swift (SwiftUI) package. Local whisper.cpp (`/opt/homebrew/bin/whisper-server`, 1.9.5) with this app's own copy of `ggml-large-v3-turbo-q5_0.bin`. |
| Location | `~/Documents/work_folder/huddle-helper`, in its own git repo. |
| Consent | No reminder in the app. |

Assumptions:
- Everyone else in the huddle is labelled **Them**, because their voices all arrive mixed in Slack's output.
- Speech is transcribed on the Mac. Only the transcript text goes to Claude.

## How it works

```
Mac output (global Core Audio process tap) ──┐
                                             ├─ 16 kHz mono ─ chunker (pause or 6 s) ─ whisper-server ─ transcript lines
AirPods mic (AVAudioEngine input) ───────────┘                                                         │
                                                                                                     panel captions
Question ───────── new lines of the call + the question ── long-running claude -p (Sonnet) ── answer in panel
Stop ── full transcript + explanations ── claude -p (summary) ── ~/Documents/huddle-notes/YYYY-MM-DD HHmmss.md
```

- **System audio:** a Core Audio *process tap* (`CATapDescription` global tap, macOS 14.2+) in an aggregate device. It needs no virtual driver like BlackHole. Permission comes from `NSAudioCaptureUsageDescription`.
- **Mic:** the `AVAudioEngine` input node. It shares the AirPods mic with Slack.
- **Chunker:** one per source. A chunk is cut at a 600 ms pause or at 6 s, whichever comes first. Silent chunks are dropped before whisper, which stops whisper from inventing "Thank you." on silence. Lines are ordered by the time each chunk started.
- **whisper-server:** the app starts it as a child process on `127.0.0.1:8179`, stops it when the app quits, and posts each chunk as a WAV file to `/inference`.
- **Claude call:** one long-running `claude -p --model sonnet --input-format stream-json --output-format stream-json --setting-sources "" --strict-mcp-config --no-session-persistence --system-prompt <role + repo notes + answer format>`. The summary is a one-shot `claude -p` with no tools. See "Changes" for the tools and the notes.

## Files

```
huddle-helper/
  Package.swift
  Sources/HuddleHelper/
    App.swift          SwiftUI app, floating NSPanel, global shortcuts (Carbon RegisterEventHotKey)
    PanelView.swift    captions, Start/Stop, question box, Explain button, answer
    AudioCapture.swift process tap + mic → 16 kHz mono buffers per source
    Chunker.swift      pause/6 s cutting, silence drop, WAV encoding
    Whisper.swift      start whisper-server, POST chunk, parse text
    Session.swift      transcript lines (time, speaker, text), explanations, ordering
    Claude.swift       run claude -p with the prompt over stdin, return text
    Notes.swift        summary prompt + markdown file writer
  Tests/HuddleHelperTests/
    ChunkerTests.swift  cut on pause, cut at 6 s, drop silence
    NotesTests.swift    markdown layout, IST times
  Resources/Info.plist  usage strings for system audio + mic
  build.sh              swift build -c release → HuddleHelper.app, ad-hoc codesign, copy to /Applications
  models/               whisper model (git-ignored)
```

Shortcuts: ⌃⌥S toggles Start/Stop, ⌃⌥E runs Explain. Both can be changed in `App.swift`.

## Build order (each step checked before the next)

0. **Risk spike: can the app capture a real huddle?** Write a 60-line script that taps the global output for 10 s during a real Slack huddle with AirPods in call mode, saves a WAV and runs `whisper-cli` on it.
   *Pass:* his words appear in the text. *Fail:* stop and re-plan (fallback: tap only the Slack processes).
1. **Scaffold:** set up `Package.swift`, `Info.plist`, `build.sh`, `.gitignore`, then `git init` and copy the model in. *Check:* the app launches and macOS asks for System Audio Recording and Microphone access.
2. **Audio → text:** wire `AudioCapture` + `Chunker` + `Whisper` and print transcript lines to the console. *Check:* `say` played through the speakers comes out as Them and your voice as Me, within about 1 s of each chunk ending. `swift test` passes.
3. **Panel:** build the floating panel with live captions, Start/Stop and the shortcuts. *Check:* the panel stays on top of VS Code and Slack, and the shortcuts work while another app has focus.
4. **Explain:** connect `Claude.swift` to the button and the question box. *Check:* an answer appears on the panel and a typical answer takes under 10 s.
5. **Summary + notes:** on Stop, run the summary and write the markdown file. *Check:* the file has all four summary sections and the full transcript, and nothing audio-related is written to disk.
6. **End-to-end:** run one real huddle with your lead. Note how long captions lag, how good the explanations are, and how much plan usage it takes.

## Left out on purpose

These are not in v1: replay at slower speed, a jargon word list for whisper, auto-detecting huddles, telling remote speakers apart, saving audio, a consent reminder, streaming Claude's answer word by word, settings UI.

## Risks

- **AirPods in call mode:** when Slack opens the AirPods mic, Bluetooth switches to a low-quality call profile. Captions may be less accurate. Step 0 checks this.
- **Usage:** each answer sends only the new lines of the call, plus the repo notes once per process (about 9k tokens for two repos).
- **Shared output:** music or videos playing during the call end up in the transcript as **Them**.

## Changes since v1 (2026-12-13)

Decided later with the user; these replace the v1 rows above where they differ.

| Area | Decision |
|---|---|
| Auto-answer | When the other person asks a question, answer without a button. Questions are found by word lists in `QuestionDetector`, answered after a short silence (0.6 s after "?", 1.5 s otherwise, 2.5 s if the line was cut mid-sentence). One auto answer at a time; a question during the 8 s cooldown is skipped. |
| Answers | General senior front-end answers (React and TypeScript). Key points plus a Say it script. Sonnet (Haiku was about 1.3 s faster per answer: 1.7 s against 3.0 s in a 12-answer test). Summary at the end uses Sonnet. For a question that asks for code, a "Code" section (one JavaScript block, a complete solution) replaces the Key points and "Say it" walks through it; Claude decides from the question, and the prompt says never to include code otherwise. There is no "deeper answer" (it was built, then removed). |
| Streaming | v1 left it out. The app now keeps one long-running `claude -p` process (`ClaudeChat`) with stream-json input, which removes the CLI start-up from each answer. Words arrive at once at the end of an answer, not gradually. A failed or silent process falls back to a one-shot call. |
| Speed | The four env vars in `Claude.swift` (`CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`, `DISABLE_AUTOUPDATER`, `DISABLE_TELEMETRY`, `DISABLE_ERROR_REPORTING`) cut about 3 s from each call. |
| My stories | `MyStories` reads `huddle-notes/stories/stories.md` (outside the repo) into the system prompt, only the `## ` sections marked `Status: confirmed`, without `TO CONFIRM` lines. The prompt replaces "never invent the candidate's experience" for questions about their own past: answer only from a story, say "No matching story" and offer the closest when none fits, add no fact or number the story does not state. A settings switch, on by default. |
| Mute | A button and ⌥Space drop what the microphone hears (`Me`). The call audio (`Them`) is not muted. |
| Hide from share | Panel only (not the menu bar icon). On by default, switchable. Relies on a macOS window setting that is OS-version dependent. |
| Microphone | The silence threshold follows the room's quietest level (0.002 to 0.01 RMS), so a phone speaker heard through the mic is not dropped. |

| Panel UI | A wide reading bar near the webcam (design "C1" with a "C4" dark, see-through look): question line, Key points, a narrow centred script column, history chips for the last 10 answers, a pin so a new answer does not replace the one being read, a banner for a newer answer, warnings for "visible to share" and slow Claude. The full transcript is a popover; mode, Auto-answer, Hide from share, Look and see-through are in a settings popover. Panel keys work only while the panel has focus. Dark by default (pure black); the script line you are on is tinted and moves with the down and up arrow keys or a click. |

| Chat questions | A question posted in the call chat is copied by the user and answered with ⌃⌥V (or a clipboard button); up to 4000 characters, shown on the card cut at 300. Links are not fetched. Reading the chat from the screen and fetching link pages were considered and left for later. |
| Screenshot | A camera button and ⌃⌥W capture the topmost normal window that is not ours (ScreenCaptureKit, longest side at most 1600 px, PNG in memory only), send it to the running Claude as an image block, and show a normal card labelled "From screenshot". It needs Screen Recording permission, grant it before a call. A task longer than one screen uses a tray: Shift-click or ⌃⌥⇧W adds the screen (up to 6, memory only, cleared after 2 minutes or on Stop), and a normal press answers the tray plus the current screen as one message of images in order. No cropping yet; the slower one-shot fallback cannot take images. Auto-scrolling was rejected: it needs Accessibility and the page would visibly scroll. |
| Build plan | Each answer starts with a hidden line `kind: <build, explain, fix, improve, algo, concept>; size: <small, medium, large>; confidence: <low, high>`. A build of medium or large size shows a strip under the card, "Start live coding" (also ⌃⌥K), which plans the build (see Task lane and Live coding view below). A large build gets a short first reply with no code, so it comes back in about 3 s. The question or screens are kept for 10 minutes (the newest 3 cards, memory only). This is step 1 of the live coding plan. |
| Task lane | "Start live coding" runs in a Claude process of its own (`TaskLane`): the stronger model (`opus`) at high effort, no tools, a 5-minute limit for each question (a big data table task took 23 s to plan and 144 s to write in one go, so 180 s was too close), a fresh process for every task. Stage 1 (about 20 s) returns markdown sections (Understood, Unclear, Ask the interviewer, Approach, Files, Steps, Say first), read by heading (`TaskPlan`); an unreadable reply is shown as it came. The code is then written one step at a time (`### N. title`, `path:`, a fenced block, `Say:`), then a `## Check` and `## Talk track` wrap-up, so step 1 is ready in seconds. A fresh process that has to carry on is given the plan and the steps so far. The live lane has its own guard, so spoken questions are not blocked. Medium effort was no faster than high. Foundation reads every pipe through one shared serial queue, so an idle `bytes.lines` reader starved a second chat; `ClaudeChat` reads each pipe on a thread of its own (two tests cover it). |
| Live coding view | `TaskState` holds the plan, the current page, the done steps and the failed ones. While a task is open the panel is a 410 px column on the right edge of the usable screen (`AppDelegate.dockFrame`), restoring the bar's frame afterwards, and it does not auto-collapse. `TaskView` shows one step (file kind, title, path and place, code, what to say), the requirements and files folded away, and Back / Done, next. Next and back are ⌃⌥] and ⌃⌥[ (not the arrows, which window managers use). A live answer that arrives during a task is shown over it as "He just asked"; the next press puts it away first. End task or Stop closes it and the solution (the steps written, the checks, the talk track) goes to the notes. During a task the screen keys change meaning: ⌃⌥W is **Check my code** (the front window is captured and compared with the current step, the requirements and the planned code; the reply is read by heading into `CheckResult`: file, done, differs, missing, a fix, requirements met, and how far ahead the code already is) and ⌃⌥⇧W is **Add screen** (new requirements join the list). Both go to a quick Sonnet process of their own (`TaskLane.check`, reused for six looks, one retry), not to the steps' process, and each question carries its own context. Files looked at are kept (last four, memory only) for a wiring check across them. Not built yet: a hint ladder (code is shown by default, so there is nothing to reveal), a round timer (it shows minutes elapsed), and re-writing steps after a new requirement is added.. Reworking: `Rework` reads the reply (edits to finished steps, the new steps, a sentence), `TaskPlan.applyRework` keeps the steps before the current one and notes the change in `rawPlan` for a fresh process; `Session.reworkSteps` cancels and awaits the step writer first, then writes the new steps from the current one on. Requirements come from `noteAdded` (screen, clipboard through `addRequirement`, or an accepted spoken `suggested`, read by `SpokenRequirement` from a Sonnet look: 19 of 20 sample sentences right, no question taken for a requirement). |
| Repo mode removed | There is one flow; the Repo/Interview mode choice, the per-answer `claude` process that read one hardcoded repo, and every mention of that repo are gone. |
| Repo knowledge | Notes about your own repos live outside this git repo in `~/Documents/huddle-notes/repo-knowledge/<repo>/` (`digest.md` and `glossary.md` go into the instructions at Start; `overview.md` and `index/*.md` are read on demand with Read/Grep/Glob, from that folder only, never the real repos). A "Use repo knowledge" switch (on by default) turns it off, which also removes the tools. Answers about the repos are first person and add "Not in repo notes" as the first Key points bullet when the notes do not cover it. Any subfolder with a `digest.md` is picked up. |

Not done: Jev (a decision model) as a gate for auto-answer was considered and dropped. A pace-following script highlight and a cue-card view were designed but not built. An auto-collapse of the bar when idle was built, then removed again because it kept hiding the bar while it was needed.
