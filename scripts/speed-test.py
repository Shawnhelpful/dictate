"""
Plays recordings into the engine the way the app does and times the answer after the key is let go, next to the time
without the head start, and checks both give the same text.
    ~/.dictate-python/root/envs/dictate/bin/python -I scripts/speed-test.py <16 kHz mono wav> <speed> <start:end> ...
speed 1 is real time (use it for timings); higher only checks the text.
"""
import base64, json, os, subprocess, sys, tempfile, time
import soundfile as sf
H, here = os.path.expanduser('~'), os.path.dirname(os.path.abspath(__file__))
p = subprocess.Popen([sys.executable, '-I', here + '/../engine/worker.py', H + '/Library/Application Support/Dictate/engine/models/large'],
                     stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, stderr=open(tempfile.gettempdir() + '/speed-test.log', 'w'))
p.stdout.readline()
audio, _ = sf.read(sys.argv[1], dtype='int16')
speed, same = float(sys.argv[2]), 0
def send(o): p.stdin.write(json.dumps(o) + '\n'); p.stdin.flush()
with tempfile.TemporaryDirectory() as tmp:
    for n, span in enumerate(sys.argv[3:]):
        a, b = (float(x) for x in span.split(':'))
        clip = audio[int(a * 16000):int(b * 16000)]
        sf.write(tmp + '/c.wav', clip, 16000)
        o = {'language': 'en', 'clean': True}
        t0 = time.time()
        for i in range(0, len(clip), 1600):
            wait = t0 + min(i + 1600, len(clip)) / 16000 / speed - time.time()
            if wait > 0: time.sleep(wait)
            send({'stream': f's{n}', 'pcm': base64.b64encode(clip[i:i + 1600].tobytes()).decode(), **o})
        t = time.time(); send({'id': f's{n}', 'wav': tmp + '/c.wav', **o}); r = json.loads(p.stdout.readline()); fast = time.time() - t
        t = time.time(); send({'id': f'p{n}', 'wav': tmp + '/c.wav', **o}); q = json.loads(p.stdout.readline()); plain = time.time() - t
        ok = r.get('text') == q.get('text'); same += ok
        print(f'{b - a:5.1f}s  {fast * 1000:4.0f} ms  (without head start {plain * 1000:4.0f})  {"same" if ok else "DIFFERENT"}', flush=True)
        if not ok: print('   stream:', r, '\n   plain: ', q)
print(f'{same} of {len(sys.argv) - 3} the same')
p.stdin.close(); p.wait(20)
