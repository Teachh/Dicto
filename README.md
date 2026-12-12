# Dicto

Voice dictation for macOS that runs **100% on your Mac**. Press a shortcut, speak, press it again, and your words are typed into whatever app you are using: your editor, browser, Slack, a chat with an AI assistant, anything with a text cursor.

- **Private:** audio is transcribed on your Mac and never leaves it.
- **Accurate:** powered by OpenAI's Whisper (`large-v3-turbo`) through [WhisperKit](https://github.com/argmaxinc/WhisperKit), with good support for Spanish and English, including technical terms.
- **Yours:** add your own words (names, acronyms, product names) so Dicto always spells them right.
- **Open source** and lives quietly in your menu bar.

## Requirements

- A Mac with Apple Silicon (M1 or later)
- macOS 14 Sonoma or later
- About 3 GB of free disk space for the speech model

## Install

Dicto is installed with [Homebrew](https://brew.sh). If you don't have Homebrew yet, install it first from [brew.sh](https://brew.sh).

```bash
brew install --cask teachh/dicto/dicto
```

That single command adds the Dicto repository and installs the app into `/Applications`. Then open it:

```bash
open /Applications/Dicto.app
```

Or open it from Launchpad or Spotlight like any other app.

### Update

```bash
brew update && brew upgrade --cask teachh/dicto/dicto
```

### Uninstall

```bash
brew uninstall --cask dicto
```

To also delete your settings, your vocabulary and the downloaded speech model (about 3 GB):

```bash
brew uninstall --zap --cask dicto
```

## First launch

1. **Wait for the model.** The first time Dicto starts, it downloads the speech model (about 3 GB) and prepares it. This can take several minutes. It only happens once. Click the Dicto icon in the menu bar to see the progress. Dicto can't dictate until it says **Ready**.
2. **Grant two permissions** (System Settings › Privacy & Security):
   - **Microphone**: macOS asks the first time you dictate.
   - **Accessibility**: Dicto asks when it opens. It is needed to paste the text into the active app. You can also grant it from **Settings › General › Request access**.

Dicto has no Dock icon. Look for its logo in the menu bar, at the top right of your screen.

## How to use it

1. Click where you want the text to appear.
2. Press **⌥ Space** (Option + Space). Dicto starts listening and a small indicator appears on screen.
3. Speak.
4. Press **⌥ Space** again. Dicto transcribes what you said and pastes it at the cursor.

Your clipboard is restored right after pasting, so Dicto doesn't overwrite what you had copied.

Click the Dicto icon in the menu bar to see its status, copy your **last transcription** again, open **Settings**, or **Quit**.

### Settings

- **General**
  - **Start / stop dictation:** change the global shortcut. Click the button and press the new combination. It must include ⌘, ⌥ or ⌃. Press Esc to cancel, or **Reset** to go back to ⌥ Space.
  - **Language:** *Auto-detect* picks the language of each dictation (Spanish or English). If it guesses wrong on short phrases, fix it to **Spanish** or **English**.
  - **Permissions:** shows whether Microphone and Accessibility are granted, with buttons that open the right System Settings pane.
- **Vocabulary:** teach Dicto your own words (see below).

### Custom vocabulary

Speech models often get unusual words wrong: a product name, a person, an acronym, an invented word. Add them in **Settings › Vocabulary**:

| Field | Example | What it does |
|---|---|---|
| Exact term | `Efimer` | The spelling you want in your text |
| Misheard variants | `efímero, efimer` | Things Dicto might hear instead. They are replaced by the exact term |

Dicto uses your vocabulary in two ways: it guides the speech model toward your words while listening, and afterwards it replaces any misheard variant with the exact spelling (matching whole words only, ignoring upper/lower case).

The vocabulary list can be **exported** and **imported** from the same screen, to back it up or move it to another Mac. It is stored in `~/Library/Application Support/Dicto/vocabulary.json`.

Tip: keep the list focused on words the model really gets wrong. The speech model can take into account around 200 tokens of vocabulary, so a few dozen terms is the sweet spot.

## Privacy

- Audio is processed on your Mac. It is never uploaded.
- The only network access is the one-time download of the speech model (and its tokenizer) from Hugging Face.
- Dicto does not collect analytics or usage data.

## Troubleshooting

**I don't see the menu bar icon.**
Dicto only lives in the menu bar. If your menu bar is crowded, or your Mac has a notch, macOS may hide some icons. Quit a few other menu bar apps, or hold ⌘ and drag icons to make room.

**Pressing the shortcut does nothing.**
Check the status in the Dicto menu. While it says *Downloading model…* or *Loading model…*, wait until it says *Ready*. Another app may also be using the same shortcut: change it in Settings › General.

**Accessibility says "Not granted", or the text is not pasted.**
Without Accessibility, Dicto can't press ⌘V for you, so the text is left on your clipboard instead. Open **System Settings › Privacy & Security › Accessibility**, select Dicto and remove it with **−**, then quit Dicto and open it again and use **Request access** in Settings › General.

This can happen again after updating: Dicto is not signed with an Apple Developer ID, so macOS treats each new version as a different app. The same fix applies.

**The wrong language is detected.**
Set the language explicitly in Settings › General.

## Build from source

Requires a Mac with Apple Silicon and Swift 5.10 or later (Xcode or the Command Line Tools).

```bash
git clone https://github.com/Teachh/Dicto.git
cd Dicto
swift build                # debug build
scripts/build_app.sh       # builds build/Dicto.app (release, ad-hoc signed)
open build/Dicto.app
```

You can also open `Package.swift` in Xcode.

Dicto is built with SwiftUI, [WhisperKit](https://github.com/argmaxinc/WhisperKit) and [KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts). The dependency versions are pinned in `Package.swift` to ones that compile with Swift 5.10.
