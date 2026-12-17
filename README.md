# Huddle Helper

A small Mac app that helps you follow a fast-talking colleague on a Slack huddle (or any call). It lives in the menu bar (no Dock icon) and opens a floating panel that shows **live captions** of the call, **answers questions** asked on the call as a senior front-end engineer (React and TypeScript), and writes a **summary** when the call ends. When a question is about your own repos, it answers from notes you prepared about them.

Everything runs on your Mac. Speech is turned into text locally; only the text goes to Claude, through your own Claude subscription.

## What it does

- **Live captions.** It listens to the sound your Mac plays (the other person, shown as `Them`) and to your microphone (`Me`) and shows a rolling transcript.
- **Answers.** When the other person asks a question, a card shows the question, a few **Key points** and a **Say it** script. Press **Explain** (or ⌃⌥E) to answer the latest question yourself, or type a question first. If the interviewer posts a question in the call chat, select it, press ⌘C, then press ⌃⌥V (or the clipboard button next to the gear): the copied text is answered like a spoken question, even before anything has been transcribed. Claude fixes misheard technical words. A copied link is not opened: only its text is sent. To answer a question that is on a page, or in the chat as an image, bring that window to the front and press the camera button next to the gear (or ⌃⌥W): the topmost window that is not Huddle Helper is captured once, sent to Claude as a picture, and answered. A task longer than one screen: **Shift-click** the camera button (or press ⌃⌥⇧W) on each screen to collect it, scrolling in between, then click the button (or ⌃⌥W) on the last one to answer them all together. A "2 screens" chip shows what is waiting; click it to clear. The tray holds 6 screens and empties after 2 minutes or on Stop. Nothing is drawn on screen, and the pictures are not saved.

  **Build tasks.** Every answer starts with a hidden line saying what kind of task it is (build, explain, fix, improve, algo, concept) and how big. The line is removed from the card and the notes. For a large build the first reply is short (Key points and a script, no code). For a medium or large build a strip under the card offers "Start live coding": press it or ⌃⌥K and the build is planned from the same text or screens, which are kept in memory for 10 minutes and then dropped. "Not now" hides the strip for that card. Small tasks, explanations, bugs and concept questions never show it.

  **Live coding.** "Start live coding" (the strip, or ⌃⌥K) runs in the **task lane**: a Claude process of its own, on the stronger model at high effort, so spoken questions keep being answered while it works. It plans in about 20 s (a "Plan" card stays in the history), then the panel moves to a **column on the right edge** and shows one step at a time: its title, the file (new or edit) and where, the code, and what to say. The code of each step is written in the background, one step after another, so the first is ready within seconds and the rest are ready by the time you reach them; a final page has the checks to run and a talk track. **Done, next** (⌃⌥]) marks a step done and moves on, **Back** (⌃⌥[) goes back, and **Copy step** puts the step's code on the clipboard (typing it is the default). The requirements and files are folded away under the step. If the interviewer asks something, the answer shows over the task ("He just asked") until you put it away with **Back to my task** or the next ⌃⌥]. **End task** (or Stop) closes the column and the bar returns where it was; the finished solution goes to the notes. **During a task the screen keys look at your editor instead.** **Check my code** (⌃⌥W, or the button) captures the front window, reads the editor tab and compares it with the step you are on and the requirements: it lists what is right, what differs from the plan but works the same, and what is missing (including an error message on the screen and its cause), with a small fix you can copy. The requirements it saw met get a tick. If your code already covers later steps, a button marks them done and moves on. **Add screen** (⌃⌥⇧W, or the button) takes a further screen of the task (a second page of requirements, starter code, an error) and adds any new requirements to the list. The picture goes to a quick Sonnet process of its own, so a look is not queued behind the steps being written; look at one file at a time, and after two or more files **Check how the files fit** compares their imports, exports, names and props. The last four files looked at are kept in memory until the task ends. **A change to the task.** New requirements come from Add screen, from text copied from the call chat with ⌃⌥V (during a task it is read first: a change is added to the list, a question is answered as usual), and from what the interviewer says aloud, which is only offered ("Did he add a requirement?", **Add it** or **Ignore**, gone after 20 s) and never added by itself. After any of them a card offers **Rework steps N to M**: nothing changes until you press it. It stops the steps still being written, asks the task lane to rework only the steps you have not done (the ones before the one you are on stay as typed), and lists what in the code you already typed must change ("Change what you've typed", with a sentence to say). The new steps are then written in the background as before, and the rework goes to the notes. A step that could not be written has a **Try again** button. The lane has 5 minutes for each question, a failed process is replaced and given the plan and the steps so far, and a failed plan brings the strip back. A screenshot answer that fails is also retried once on a fresh process.
- **Summary and notes.** When you press Stop, Claude writes a summary (questions asked, topics to revise, open points). It is saved with the full transcript as a markdown file in `~/Documents/huddle-notes/`, named `YYYY-MM-DD HHmmss.md` (IST).
- **Upstox look.** The panel uses the Upstox design system's Inter font and button styles. Dark is the default: pure black, quiet greys and one light accent; Light keeps the Upstox colours.

Audio is never saved to disk. It is kept in memory only long enough to transcribe it.

## Requirements

| Needed | Why |
|---|---|
| macOS 14.2 or newer | system-audio capture uses the Core Audio process tap, added in 14.2 |
| Xcode (or the Swift 5.9+ toolchain) | to build the app |
| [Homebrew](https://brew.sh) `whisper-cpp` | local speech-to-text, runs as a background server on port 8179 |
| The whisper model file | `ggml-large-v3-turbo-q5_0.bin`, about 574 MB |
| [Claude Code](https://claude.com/claude-code) CLI, logged in | answers Explain and writes the summary, using your subscription |
| The [Inter](https://rsms.me/inter/) font | the panel's typeface (falls back to the system font if missing) |

## Setup

1. **Install whisper.cpp**

   ```bash
   brew install whisper-cpp
   ```

   The app expects `/opt/homebrew/bin/whisper-server` (the default Homebrew path on Apple Silicon).

2. **Download the model into the repo's `models/` folder**

   ```bash
   mkdir -p models
   curl -L -o models/ggml-large-v3-turbo-q5_0.bin \
     https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
   ```

3. **Install and log in to the Claude Code CLI**, then check that `claude -p "hi"` works in a terminal. The app calls it as `~/.local/bin/claude`.

4. **Build and install**

   ```bash
   ./build.sh
   ```

   This builds a release binary, signs it ad hoc, and copies **HuddleHelper.app** to `/Applications`.

5. **Open it** from Applications, Launchpad or Spotlight. It starts as a waveform icon in the menu bar and shows no window; choose **Open Huddle Helper** from that menu to see the panel. The first time you start listening, macOS asks for **System Audio Recording** and **Microphone** access. Allow both. If you missed a prompt, turn them on in System Settings → Privacy & Security.

## Using it on a call

1. Join the huddle. Wearing headphones (AirPods work well) keeps your microphone from re-hearing the other person.
2. Choose **Start Listening** from the menu bar icon, or press **⌃⌥S**. The icon changes to a filled circle (no colour, so it stays subtle) and captions start after a few seconds while the model loads. Choose **Open Huddle Helper** to see them.
3. When you lose the thread, press **Explain** or **⌃⌥E**. Type a question first if you want a specific answer. It takes about 10–20 seconds.
4. When the call ends, choose **Stop Listening** or press **⌃⌥S** again. After about 20 seconds a link to the saved notes appears in the panel.

Closing the panel only hides it; listening continues and both shortcuts keep working. **Quit Huddle Helper** in the menu bar menu quits the app. If you quit during a call, it stops listening and still saves the notes.

| Shortcut | Action |
|---|---|
| ⌃⌥S | Start or stop listening |
| ⌃⌥E | Explain |
| ⌃⌥V | Answer the question on the clipboard; during a task, add a copied requirement |
| ⌃⌥W | Answer what the front window shows |
| ⌃⌥⇧W | Add the front window to the screen tray |
| ⌃⌥K | Start live coding on the build the card is offering |
| ⌃⌥] and ⌃⌥[ | During a task: Done, next, and Back |
| ⌃⌥W and ⌃⌥⇧W | During a task: Check my code, and Add screen |
| ⌘M | Mute or unmute your microphone. It replaces Minimize in every app while Huddle Helper runs |
| ⌥Space | Collapse the panel to its left rail, or open it again |
| ⌥M | Move mode: the arrow keys move the panel 20 points (Shift: 100), and holding one keeps moving it. Option with the arrows resizes instead: \u2190 narrower, \u2192 wider, \u2191 shorter, \u2193 taller, keeping the left edge and top in place. Esc or ⌥M ends it, and it ends by itself after 5 idle seconds. The arrows are taken from other apps only meanwhile |

## Answers and controls

- **How it answers.** It keeps one `claude` process running for the whole call (Sonnet), so an answer takes about 6 seconds after the question ends (about 1.3 s of that is Sonnet being slower than Haiku, which was used before). For a coding question ("write a debounce function") the card shows a full JavaScript solution in place of the Key points, with the spoken walk-through beside it; K copies the code. The end-of-call summary uses Sonnet.
- **Repo knowledge.** Put notes about your repos in `~/Documents/huddle-notes/repo-knowledge/<repo>/`: a `digest.md` (required, loaded into Claude's instructions at Start), a `glossary.md` (loaded too), and optionally an `overview.md` and `index/*.md` that Claude reads when the digest is not enough. Every subfolder with a `digest.md` counts. When a question is about those repos, the answer is in the first person, built from the notes plus general senior judgment; if the notes do not cover it, the first Key points bullet says "Not in repo notes". The **Use repo knowledge** switch (settings, on by default) turns this off: then Claude gets nothing about your repos and has no tools. These notes live outside this git repo and must not be committed.
- **Auto-answer** switch: turn off to answer only when you press Explain.
- **Mute** button or ⌘M: stops listening to your own microphone (`Me`). The call audio keeps going.
- **The reading bar.** The panel is a wide, short bar (1000×340) that opens at the top centre of the screen, close to the webcam. The question is on top, **Key points** on the left, the **Say it** script in a narrow centred column (its first sentence is bold and tinted, so it is easy to start on), and the speaking time, **Copy** and **Pin** on the right. Earlier answers are numbered **History** chips along the bottom and are never replaced. If a new answer arrives while you are reading an older or pinned one, a "New:" banner offers a jump. A red bar warns when Hide from share is off, and an amber one when Claude was slow.
- **Panel keys** (click the panel once so it has focus): ← → browse answers, 1–9 pick one, N newest, P pin, C copy the script, H toggle Hide from share. A− and A+ change the text size.
- **The left rail.** The controls are a column of icons down the left edge: Start or Stop, transcript, mute (while listening), the clipboard question, the screenshot, collapse, settings and a drag handle (press and drag it to move the panel). Collapse (or ⌥Space) shrinks the panel to just the rail, so the page under it can be read and clicked; it only collapses when you ask, and a green dot on the arrow means an answer arrived meanwhile. Starting or ending a live coding task opens it again.
- **Settings** (gear icon in the rail): Use repo knowledge, Auto-answer, Hide from share, Look (Dark by default, or Light or System), and a see-through slider for the panel background (the text stays solid).
- **Hide from share** switch (on by default): keeps the panel out of screen shares, recordings and screenshots, while you still see it. It uses a macOS window setting that behaves differently across macOS versions and sharing apps, so test it with your own share first.

## Configuration

There are no settings screens. A few values are fixed in the code on purpose, to keep it small. If you set this up on another Mac or move the folders, change these:

| Value | Where |
|---|---|
| Whisper model path (`~/Documents/work_folder/huddle-helper/models/…`) | `Sources/HuddleHelper/Whisper.swift` |
| Claude binary path (`~/.local/bin/claude`), models (`sonnet` for answers and summaries) and all prompts | `Sources/HuddleHelper/Claude.swift` |
| Repo notes folder (`~/Documents/huddle-notes/repo-knowledge`) | `Sources/HuddleHelper/RepoKnowledge.swift` |
| Notes folder (`~/Documents/huddle-notes`) | `Sources/HuddleHelper/Notes.swift` |
| Colours, fonts, buttons | `Sources/HuddleHelper/Theme.swift` |

With repo knowledge on, Claude runs inside the notes folder with only the Read, Grep and Glob tools. It cannot edit anything and does not read your repos themselves. With it off, Claude has no tools. Claude's own settings and hooks are skipped (`--setting-sources ""`).

## Development

```bash
swift build          # debug build
swift test           # unit tests (chunking, WAV encoding, notes format)
./build.sh           # release build, install to /Applications
```

**Headless mode** runs the whole pipeline without a window, for testing. It prints transcript lines, one Explain answer, the notes path, then exits:

```bash
open /Applications/HuddleHelper.app --stdout out.log --stderr err.log \
  --args --headless 20 --question "which file handles this?"
```

Use `--transcript-file call.txt` (lines like `Them: …` and `Me: …`) to skip audio and test Explain and the summary on a fixed conversation.

**Snapshot test.** Setting `HH_SNAPSHOT_DIR` renders the panel to PNG files, in light and dark and in four states, so the UI can be checked without screen recording:

```bash
HH_SNAPSHOT_DIR=/tmp/shots swift test --filter PanelSnapshotTests
```

## Project layout

```
Sources/HuddleHelper/
  App.swift          menu bar item, panel, global shortcuts, headless mode
  PanelView.swift    the reading bar UI
  AnswerCard.swift   one answer as a card, and the parser that splits Key points from the script
  Theme.swift        Upstox design tokens, button and input styles
  AudioCapture.swift system-output tap (Them) and microphone (Me)
  Chunker.swift      cuts audio into speech chunks, encodes WAV
  Whisper.swift      runs whisper-server, sends it audio
  Session.swift      transcript, auto-answer, Explain, summary flow
  QuestionDetector.swift decides if a transcript line is a question
  Claude.swift       prompts and one-shot claude CLI calls
  ClaudeChat.swift   one long-running claude process for the call
  RepoKnowledge.swift loads the notes about your repos into the prompt
  Notes.swift        builds and saves the markdown notes
Tests/HuddleHelperTests/
PLAN.md              the agreed design and decisions
build.sh             build, sign, install
```

## Known limits

- Everyone on the other end is labelled **Them**. Their voices arrive mixed in one stream.
- The microphone can pick up people talking near you, and it can re-hear the call if you use speakers instead of headphones.
- Captions are the raw output of the speech model, so technical words are often misheard (for example "scrip" as "script"). Answers and the summary correct them; the live captions do not.
- Capture is tied to the output device chosen when you press Start. If you switch headphones mid-call, stop and start again.
- The repo notes are summaries from a quick read of the code, matched to the commits in each `meta.json`. They go out of date as the code changes, and Claude can still get details wrong.
- With repo knowledge on, the digests and glossaries (about 9k tokens for two repos) go to Claude when you press Start, and a spoken answer can include details of your employer's code. Turn the switch off for an interview where you do not want that.
- Each answer sends only the new lines of the call.
- A screenshot answer sees only what is on screen in that window, sends everything visible in it (tab titles, other chats) to Claude, and cannot use the slower fallback if Claude's process has failed. Share one tab or window in the call, not the whole screen, so nothing else shows.
- Auto-answer finds questions with simple word lists. It can miss unusual phrasings and can fire on a statement that looks like a question. On a phone call, where everything reaches the microphone as `Me`, your own questions count too.

## Privacy

- Speech to text runs locally with whisper.cpp. No audio leaves your Mac and none is stored.
- The transcript text is sent to Claude through your own subscription when you press Explain or Stop, and when Auto-answer fires.
- Tell the people on the call if you transcribe them. Some workplaces require it.
