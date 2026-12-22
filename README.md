# Dictate

A Mac menu bar app: hold a key, talk, let go, and the text is pasted at the cursor. Speech is turned into text on this
Mac by Cohere Transcribe 2.0 (free, Apache 2.0); nothing is sent anywhere.

- `scripts/setup-engine.sh`: once per Mac. Python and the model (about 6 GB) in `~/.dictate-python` and
  `~/Library/Application Support/Dictate`.
- `scripts/build.sh --install`: builds the app, replaces `/Applications/Dictate.app` and opens it.
- `Dictate --check file.wav` (16 kHz mono) runs a recording through the engine; `Dictate --pictures folder` draws the window;
  `Dictate --check-keys` tests the shortcuts with made-up key presses, and
  `Dictate --check-words` the developer words ("get ignore" to git ignore, "forward slash videos" to /videos: `DevWords.swift`)
  and app names ("Chat GPT" to ChatGPT: `AppNames.swift`)
  and spoken quotes ("quote unquote fail" to "fail": `Quotes.swift`).

`Sources/Dictate/Dictation.swift` is the flow (key, record, transcribe, paste). `Engine.swift` keeps `engine/worker.py`
running so the model stays loaded. History, failed recordings and `engine.log` are in `~/Library/Application Support/Dictate`.

## Giving it to someone

`scripts/package.sh` makes `build/Dictate.dmg`, a small file; the app downloads the engine (about 5 GB) the first time it is
opened, by running the copy of `setup-engine.sh` inside it. Needs an Apple chip and macOS 14. The script says what is missing
if the file isn't signed for other Macs. Test the first run without touching this Mac's own copy:
`DICTATE_HOME=/some/empty/folder build/Dictate.app/Contents/MacOS/Dictate --setup`, then the same with `--check file.wav`.
