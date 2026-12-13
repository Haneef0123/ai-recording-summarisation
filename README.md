# Huddle Helper

A small Mac app that helps you follow a fast-talking colleague on a Slack huddle (or any call). It lives in the menu bar (no Dock icon) and opens a floating panel that shows **live captions** of the call, **explains** what was just said in plain English using your code repo for context, and writes a **summary** when the call ends.

Everything runs on your Mac. Speech is turned into text locally; only the text goes to Claude, through your own Claude subscription.

## What it does

- **Live captions.** It listens to the sound your Mac plays (the other person, shown as `Them`) and to your microphone (`Me`) and shows a rolling transcript.
- **Explain.** Press the **Explain** button (or ⌃⌥E). Claude reads the whole call so far and explains the latest part in a few plain-English bullets. You can type a question first, for example "which file handles the replay start time?", and it answers that instead. It can look through your repo, read-only, and it fixes misheard technical words.
- **Summary and notes.** When you press Stop, Claude writes a summary (what was discussed, your action items, repo files mentioned, open questions). It is saved with the full transcript as a markdown file in `~/Documents/huddle-notes/`, named `YYYY-MM-DD HHmmss.md` (IST).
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
| ⌥Space | Mute or unmute your microphone |

## Modes and controls

- **Repo mode** (default) explains the call using your code repo, as above.
- **Interview mode** answers general senior front-end questions (React and TypeScript) with no repo. It answers by itself: when the other person asks a question, a card shows the question, a few **Key points** and a **Say it** script. It keeps one `claude` process running for the whole call (Sonnet), so an answer takes about 6 seconds after the question ends (about 1.3 s of that is Sonnet being slower than Haiku, which Interview mode used before). For a coding question ("write a debounce function") the card shows a full JavaScript solution in place of the Key points, with the spoken walk-through beside it; K copies the code. The end-of-call summary uses Sonnet.
- **Auto-answer** switch: turn off to answer only when you press Explain.
- **Mute** button or ⌥Space: stops listening to your own microphone (`Me`). The call audio keeps going.
- **The reading bar.** The panel is a wide, short bar (1000×340) that opens at the top centre of the screen, close to the webcam. The question is on top, **Key points** on the left, the **Say it** script in a narrow centred column (its first sentence is bold and tinted, so it is easy to start on), and the speaking time, **Copy** and **Pin** on the right. Earlier answers are numbered **History** chips along the bottom and are never replaced. If a new answer arrives while you are reading an older or pinned one, a "New:" banner offers a jump. A red bar warns when Hide from share is off, and an amber one when Claude was slow.
- **Panel keys** (click the panel once so it has focus): ← → browse answers, 1–9 pick one, N newest, P pin, C copy the script, H toggle Hide from share. A− and A+ change the text size.
- **Settings** (gear icon): mode, Auto-answer, Hide from share, Look (Dark by default, or Light or System), and a see-through slider for the panel background (the text stays solid).
- **Hide from share** switch (on by default): keeps the panel out of screen shares, recordings and screenshots, while you still see it. It uses a macOS window setting that behaves differently across macOS versions and sharing apps, so test it with your own share first.

## Configuration

There are no settings screens. A few values are fixed in the code on purpose, to keep it small. If you set this up on another Mac or move the folders, change these:

| Value | Where |
|---|---|
| Whisper model path (`~/Documents/work_folder/huddle-helper/models/…`) | `Sources/HuddleHelper/Whisper.swift` |
| Claude binary path and the repo Claude reads (`ui-pro-web-3`) | `Sources/HuddleHelper/Claude.swift` |
| Claude models (`sonnet` for Repo mode, Interview answers and summaries) and all prompts | `Sources/HuddleHelper/Claude.swift` |
| Notes folder (`~/Documents/huddle-notes`) | `Sources/HuddleHelper/Notes.swift` |
| Colours, fonts, buttons | `Sources/HuddleHelper/Theme.swift` |

Claude runs inside the repo folder with only the Read, Grep and Glob tools. It cannot edit anything. The repo's own Claude settings and hooks are skipped (`--setting-sources ""`), so nothing like a typecheck runs after an answer.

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
  ClaudeChat.swift   one long-running claude process for Interview mode
  Notes.swift        builds and saves the markdown notes
Tests/HuddleHelperTests/
PLAN.md              the agreed design and decisions
build.sh             build, sign, install
```

## Known limits

- Everyone on the other end is labelled **Them**. Their voices arrive mixed in one stream.
- The microphone can pick up people talking near you, and it can re-hear the call if you use speakers instead of headphones.
- Captions are the raw output of the speech model, so technical words are often misheard (for example "scrip" as "script"). Explain and the summary correct them; the live captions do not.
- Capture is tied to the output device chosen when you press Start. If you switch headphones mid-call, stop and start again.
- Claude reads the repo as it is on disk, on whatever branch is checked out.
- Repo mode sends the whole transcript with every Explain, which uses more of your Claude plan's limits. Interview mode sends only the new lines.
- Auto-answer finds questions with simple word lists. It can miss unusual phrasings and can fire on a statement that looks like a question. On a phone call, where everything reaches the microphone as `Me`, your own questions count too.

## Privacy

- Speech to text runs locally with whisper.cpp. No audio leaves your Mac and none is stored.
- The transcript text is sent to Claude through your own subscription when you press Explain or Stop, and when Auto-answer fires.
- Tell the people on the call if you transcribe them. Some workplaces require it.
