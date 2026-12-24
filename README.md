# Typess

**Talk instead of typing. Free, open source, and private.**

Typess is voice dictation for Mac and iPhone. You speak, and clean, proofread text appears where your cursor is, in any app. Speech recognition and proofreading both run on your own device: there is no account, no subscription, and your voice never leaves your machine.

It is built for people who think faster than they type, and especially for people whose spoken English is rough. Typess fixes the grammar before the text is pasted, so colleagues and AI coding assistants understand you on the first read.

| You say | Typess types |
| --- | --- |
| So yesterday I am try to run the build script but it give me error say that the module not found, and I already install it two time, so can you look what is wrong in the package dot json and fix it, and also don't change the test files. | Yesterday I tried to run the build script, but it gave an error saying "module not found." I've already installed it twice. Can you check what's wrong in package.json and fix it? Also, please do not modify the test files. |
| Um, so I think we should, uh, meet on Tuesday, no wait, on Wednesday at three p m | I think we should meet on Wednesday at 3pm. |
| 这个 function 有点问题，就是 when the input is empty 它会 crash，帮我 fix 一下 | 这个 function 有点问题：当输入为空时会崩溃，帮我修一下。 |

## What it does

- **Works in every app.** On Mac, hold a key and speak. On iPhone, use the Typess keyboard.
- **Proofreads as it goes.** Removes "um" and "uh", applies your self-corrections ("Tuesday, no wait, Wednesday"), and fixes grammar, word choice and sentence structure.
- **Keeps your meaning.** It does not add ideas, summarize, translate, or answer the question you dictated.
- **Three levels.** Off (exactly what was heard), Light (fillers and punctuation), Proofread (also grammar and structure).
- **Fast.** In tests on an Apple silicon Mac, a 10-second clip was transcribed and proofread in about one second.
- **Private.** Everything runs locally. Typess makes no network requests of its own.

## Status

| Platform | State |
| --- | --- |
| macOS 14+ (Apple silicon) | Working. |
| iOS / iPadOS 26+ | Early. The app builds and runs, but dictation and the keyboard have not yet been verified on a physical device. Testers welcome. |

## Mac

### Install

You need [Homebrew](https://brew.sh) and the Xcode command line tools.

```sh
brew install whisper-cpp
git clone https://github.com/bluehawana/typess.git
cd typess
./build.sh install
```

The script builds the app, downloads the speech model on first run (about 550 MB), copies Typess to `/Applications` and opens it.

On first launch, grant two permissions in System Settings → Privacy & Security:

- **Microphone**, to hear you.
- **Accessibility**, to notice the dictation key and paste the text.

### Proofreading model

Typess looks for a proofreading model in this order and uses the first one it finds:

1. **[Ollama](https://ollama.com)** with the model named in the settings. Pull any small instruction-following model and put its name in `cleanupModel`.
2. **The model built into macOS 26 and later** on Macs with Apple Intelligence turned on. Nothing to install.
3. Neither: Typess pastes the raw transcript.

### Use

| Action | Result |
| --- | --- |
| Hold **Right Option**, speak, release | Text is pasted at the cursor |
| Tap **Right Option** once | Hands-free: keeps listening until you tap again |
| **Esc** while listening | Cancel |

The mic icon in the menu bar lets you choose the polish level and language, copy recent dictations again, and open the settings.

### Settings

Menu bar icon → **Edit Settings…** opens `~/Library/Application Support/Typess/config.json`. Choose **Reload Settings** after saving.

| Key | Default | Meaning |
| --- | --- | --- |
| `hotkey` | `rightOption` | `rightOption`, `rightCommand`, `rightControl` or `fn` |
| `language` | `auto` | Whisper language code such as `en`, `zh` or `sv`, or `auto` |
| `cleanupEnabled` | `true` | Polish the transcript |
| `polishStyle` | `proofread` | `proofread` or `light` |
| `cleanupModel` | `qwen3.5-4b:q4` | Ollama model used for polishing |
| `vocabulary` | `[]` | Names and jargon to spell correctly, for example `["Kubernetes", "Typess"]` |
| `appendSpace` | `true` | Add a space after each dictation |
| `restoreClipboard` | `true` | Put your clipboard back after pasting |

## iPhone and iPad

The iOS app uses the speech recognizer and language model that ship with iOS 26, so there is nothing to download or configure. Polishing needs a device with Apple Intelligence; on other devices Typess types exactly what it hears.

### Build

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
cd ios
cp Local.xcconfig.example Local.xcconfig   # fill in your team ID and a bundle prefix
xcodegen
open Typess.xcodeproj
```

Select the **TypessApp** scheme and your device, then run. `Local.xcconfig` is ignored by git, so your team ID stays on your machine.

### Use

- **In the app:** tap the mic, speak, tap again. The polished text is copied to the clipboard.
- **In any app:** add the keyboard under Settings → General → Keyboard → Keyboards → Add New Keyboard → Typess, then turn on **Allow Full Access** for it. Switch to the Typess keyboard with the globe key and tap the mic.

iOS does not let keyboards use the microphone. The first tap of the day therefore opens the Typess app to start a session; swipe back to your app and the keyboard's mic works from then on. The session ends by itself after 10 minutes without a dictation. Full Access is what allows the keyboard and the app to talk to each other; Typess does not use it for anything else.

## How it works

```
            Mac                                   iPhone
  hold key ─► microphone                tap mic ─► microphone
                 │                                    │
        whisper.cpp server                 Apple SpeechAnalyzer
        (large-v3-turbo)                      (on device)
                 │                                    │
     Ollama, or Apple's model              Apple's on-device model
                 │                                    │
        paste at the cursor               keyboard types the text
```

Both apps share one set of proofreading instructions (`Sources/TypessCore/Polish.swift`), so they behave the same way.

| Path | Contents |
| --- | --- |
| `Sources/TypessCore` | Proofreading prompts and result checks, shared by both apps |
| `Sources/Typess` | The Mac menu bar app |
| `ios/App` | The iOS app: recording, recognition, proofreading |
| `ios/Keyboard` | The iOS keyboard extension |
| `ios/Shared` | State the iOS app and keyboard share |

## Development

```sh
swift build -c release
.build/release/Typess --transcribe clip.wav      # run a 16 kHz mono WAV through the whole pipeline
.build/release/Typess --polish "he go to school yesterday"   # run only the polish step
```

Tests:

```sh
swift test                                       # unit tests for the shared core and the Mac app
scripts/live-test.sh "Please add a spinner"      # end-to-end check of the installed Mac app
```

The live test opens a small window, holds the dictation key, speaks the sentence through the speakers and prints what Typess pasted. Run it in a quiet room, and give your terminal the Accessibility permission so it can press the key. Set `TYPESS_TEST_MODE=tap` to test hands-free mode.

Mac logs are in `~/Library/Logs/Typess/`. Set `"saveLastRecording": true` in the settings to keep the most recent recording there as `last.wav` when you are troubleshooting recognition.

## Known limits

- The proofreader is a small local model. It occasionally rewords more than needed, and in sentences that mix Chinese and English it tends to turn the English parts into Chinese.
- On iPhone you choose one dictation language at a time. On Mac, Whisper detects the language automatically.
- The Mac app is Apple silicon only and is not notarized; build it yourself with the steps above.

## Contributing

Issues and pull requests are welcome, especially reports from real iPhones and iPads, and proofreading examples in other languages.

## License

MIT. See `LICENSE`.
