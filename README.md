# Typess

Voice dictation for macOS that runs entirely on this Mac. Hold a key, speak, release: the text is typed into whichever app has focus.

## How it works

1. Hold **Right Option** and speak; release to finish. A quick tap starts hands-free mode; tap again to finish. **Esc** cancels.
2. The recording goes to a local `whisper-server` (whisper.cpp, large-v3-turbo model).
3. A local Ollama model proofreads the transcript: it removes filler words, applies self-corrections, and fixes grammar, word choice and sentence structure (menu bar → Polish to choose Off, Light or Proofread). If Ollama is not running, the raw transcript is used.
4. The result is pasted at the cursor and the previous clipboard contents are put back.

## Build

    ./build.sh            # builds build/Typess.app
    ./build.sh install    # also copies it to /Applications and launches it

Requires `brew install whisper-cpp` and, for the polish step, Ollama with the model named in the settings.

On first launch grant **Microphone** and **Accessibility** (System Settings → Privacy & Security). Accessibility is what lets the app see the dictation key and paste.

## Settings

Menu bar icon → Edit Settings… opens `~/Library/Application Support/Typess/config.json`; choose Reload Settings after saving.

| Key | Default | Meaning |
| --- | --- | --- |
| `hotkey` | `rightOption` | `rightOption`, `rightCommand`, `rightControl` or `fn` |
| `language` | `auto` | Whisper language code, or `auto` |
| `cleanupEnabled` | `true` | Polish the transcript with the local model |
| `polishStyle` | `proofread` | `proofread` also fixes grammar and sentence structure; `light` only removes fillers and fixes punctuation |
| `cleanupModel` | `qwen3.5-4b:q4` | Ollama model used for polishing |
| `vocabulary` | `[]` | Names and jargon to spell correctly |
| `appendSpace` | `true` | Add a space after each dictation |
| `restoreClipboard` | `true` | Put the clipboard back after pasting |

Logs are in `~/Library/Logs/Typess/`.

Test the pipeline without the app: `.build/release/Typess --transcribe clip.wav` (16 kHz mono WAV), or only the polish step with `.build/release/Typess --polish "some text"`.

## License

MIT. See `LICENSE`.
