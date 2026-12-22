"""
The speech engine. The app keeps one of these running so the model stays in memory.

    python -I worker.py <model folder>

One JSON object per line each way. First line out: {"ready": true}.
in:  {"stream": "<id>", "pcm": "<base64, 16 kHz mono 16-bit>", "language": "en" or null, "clean": true}
         sound as it is recorded, so most of the work is done before the key is let go. No answer.
     {"cancel": "<id>"}
     {"id": "<id>", "wav": "<16 kHz mono WAV>", "language": ..., "clean": ...}
         the finished recording. It is always what the answer is made from; the stream only makes it quicker.
out: {"id": "...", "text": "...", "ms": 150}   or   {"id": "...", "error": "..."}
Ends when stdin closes, which is when the app quits.

How the stream helps: while the user talks, the sound so far is transcribed at every pause and every 1.5 s, giving a
draft. The finished recording is then encoded once and the draft checked against it in one step of the model; only
words that differ are written one by one. Each word kept is the one the model picks for the full recording.
"""
import base64, json, os, queue, sys, threading, time

# Never touch the network: everything runs from the model folder.
os.environ['HF_HUB_OFFLINE'] = '1'
os.environ['TRANSFORMERS_OFFLINE'] = '1'
os.environ['HF_HUB_DISABLE_TELEMETRY'] = '1'

# Libraries print to stdout; keep the real one for answers only.
answers = os.fdopen(os.dup(1), 'w', buffering=1)
os.dup2(2, 1)

import numpy as np
import soundfile as sf
import torch
from transformers import AutoModelForSpeechSeq2Seq, AutoProcessor

RATE = 16000
FRAME = 320            # 20 ms
DRAFT_EVERY = 1.5      # seconds of new sound between drafts when there is no pause
PAUSE = 0.16           # seconds of quiet that count as a pause

TRACE = bool(os.environ.get('DICTATE_TRACE'))  # timings to stderr, for scripts/speed-test.py

device = 'mps' if torch.backends.mps.is_available() else 'cpu'
processor = AutoProcessor.from_pretrained(sys.argv[1])
model = AutoModelForSpeechSeq2Seq.from_pretrained(
    sys.argv[1], dtype=torch.bfloat16 if device == 'mps' else torch.float32).to(device).eval()
EOS = model.generation_config.eos_token_id


def say(o):
    answers.write(json.dumps(o) + '\n')
    answers.flush()


class Interrupted(Exception):
    pass


@torch.inference_mode()
def write(audio, language, clean, guess, stop=None):
    """The model's words (token ids) for up to 35 s of sound, using `guess` as a draft."""
    began = time.time()
    inputs = processor.apply_transcription_request(
        audio, language=language, transcript_mode='clean' if clean else 'verbatim').to(device, dtype=model.dtype)
    mask = inputs['attention_mask']
    if stop and stop():
        return list(guess)
    encoded = model.model.encoder(inputs['input_features'], attention_mask=mask)
    feed, guess, out, cache, misses, steps = inputs['decoder_input_ids'][0].tolist(), list(guess), [], None, 0, 0
    while len(out) < 1000:
        if stop and stop():
            out += guess  # not checked yet, but still the best draft there is
            break
        steps += 1
        r = model(encoder_outputs=encoded, attention_mask=mask, cache=cache, use_cache=True,
                  decoder_input_ids=torch.tensor([feed + guess], device=device))
        cache = r.cache
        picks = r.logits[0, len(feed) - 1:].argmax(-1).tolist()  # picks[i] follows guess[:i]
        n = 0
        while n < len(guess) and picks[n] == guess[n]:
            n += 1
        out += guess[:n]
        if picks[n] == EOS:
            break
        out.append(picks[n])
        if n < len(guess):
            cache.crop(n - len(guess))  # negative: how many to take off the end
            misses += 1
            rest = guess[n:]
            # Line the rest of the draft up again after the word that changed.
            at = rest.index(picks[n]) if picks[n] in rest[:6] else 0
            guess = rest[at + 1:] if misses < 6 else []
        else:
            guess = []
        feed = [picks[n]]
    if TRACE:
        print(f'{len(audio) / RATE:.1f}s of sound, {len(out)} words, {steps} steps, {misses} changed, '
              f'{(time.time() - began) * 1000:.0f} ms{" (interrupted)" if stop and stop() else ""}', file=sys.stderr, flush=True)
    return out


def loudness(audio):
    n = len(audio) // FRAME
    return np.sqrt((audio[:n * FRAME].reshape(n, FRAME) ** 2).mean(1)) if n else np.zeros(0)


class Recording:
    """What is known so far about one recording."""

    def __init__(self, id=None, language='en', clean=True):
        self.id, self.language, self.clean = id, language, clean
        self.parts, self.samples = [], 0
        self.done = {}      # finished 30 to 35 s pieces of a long recording: (start, end) -> token ids
        self.draft = {}     # start of the last piece -> token ids
        self.covered = 0    # samples the last complete draft heard
        self.text = None    # its text

    def pieces(self, audio):
        """The same split the model's own processor makes: long recordings are cut in quiet spots every 30 to 35 s."""
        fe = processor.feature_extractor
        if len(audio) <= (fe.max_audio_clip_s - fe.overlap_chunk_second) * RATE:
            return [audio]
        return [c.numpy() for c in fe._split_audio_chunks_energy(torch.from_numpy(audio))]

    def transcribe(self, audio, stop=None):
        at, texts, pieces = 0, [], self.pieces(audio)
        for i, piece in enumerate(pieces):
            key, last = (at, at + len(piece)), i == len(pieces) - 1
            ids = self.done.get(key)
            if ids is None:
                ids = write(piece, self.language, self.clean, self.draft.get(at, []), stop)
                self.draft[at] = ids
                if stop and stop():
                    raise Interrupted
                if not last:
                    self.done[key] = ids
            texts.append(processor.tokenizer.decode(ids, skip_special_tokens=True).strip())
            at += len(piece)
        self.covered = len(audio)
        self.text = ('' if self.language in ('ja', 'zh') else ' ').join(t for t in texts if t)
        return self.text

    def quiet_since(self, audio, start, floor_times=2.0):
        """True when nothing after `start` rises above the room's own noise. Any doubt means False."""
        levels = loudness(audio)
        after = levels[start // FRAME:]
        return len(levels) > 25 and (len(after) == 0 or after.max() < floor_times * np.percentile(levels, 10))

    def finish(self, audio):
        # The user stopped talking, a draft heard all of it plus the start of the quiet, and then let go.
        if self.text and self.covered <= len(audio) and self.quiet_since(audio, max(0, self.covered - int(PAUSE * RATE))):
            return self.text
        return self.transcribe(audio)

    def wants_draft(self):
        new = self.samples - self.covered
        if self.samples < 0.6 * RATE or new < 0.1 * RATE:
            return False
        if new >= DRAFT_EVERY * RATE:
            return True
        audio = self.audio()
        return self.quiet_since(audio, len(audio) - int(PAUSE * RATE)) and \
            not self.quiet_since(audio, max(0, self.covered - int(PAUSE * RATE)))

    def audio(self):
        if len(self.parts) > 1:
            self.parts = [np.concatenate(self.parts)]
        return self.parts[0] if self.parts else np.zeros(0, 'float32')


def main():
    # The first run is slow while the GPU code is prepared, so do it before anyone is waiting.
    for seconds in (3, 10):
        write(np.random.default_rng(0).normal(0, 0.003, RATE * seconds).astype('float32'), 'en', True, [])
    say({'ready': True})

    jobs = queue.Queue()
    urgent = threading.Event()  # a finished recording is waiting: drop the draft being made

    def read():
        for line in sys.stdin:
            try:
                job = json.loads(line)
            except ValueError:
                continue
            if 'stream' not in job:
                urgent.set()
            jobs.put(job)
        urgent.set()
        jobs.put(None)

    threading.Thread(target=read, daemon=True).start()
    now = Recording()
    while True:
        job = jobs.get()
        if job is None:
            return
        if 'stream' in job:
            try:
                if now.id != job['stream']:
                    now = Recording(job['stream'], job.get('language'), job.get('clean', True))
                part = np.frombuffer(base64.b64decode(job['pcm']), '<i2').astype('float32') / 32768
                now.parts.append(part)
                now.samples += len(part)
                if jobs.empty() and now.wants_draft():
                    now.transcribe(now.audio(), urgent.is_set)
            except Interrupted:
                pass
            except Exception as e:  # a draft is only a head start
                print(f'draft: {type(e).__name__}: {e}', file=sys.stderr, flush=True)
                now.covered = now.samples
                now.text = None
            continue
        urgent.clear()
        if 'cancel' in job:
            now = Recording()
            continue
        try:
            started = time.time()
            audio, rate = sf.read(job['wav'], dtype='float32')
            if rate != RATE:
                raise ValueError(f'expected 16 kHz, got {rate}')
            if now.id != job['id']:
                now = Recording(job['id'], job.get('language'), job.get('clean', True))
            text = now.finish(audio)
            say({'id': job['id'], 'text': text, 'ms': int((time.time() - started) * 1000)})
        except Exception as e:
            say({'id': job.get('id'), 'error': f'{type(e).__name__}: {e}'})
        now = Recording()


main()
