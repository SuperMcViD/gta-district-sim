"""Generate CC0-clean synthesized dual-tone car horn WAV."""
import math
import struct
import wave
from pathlib import Path

out = Path(__file__).resolve().parents[1] / "assets/audio/vehicles/horn.wav"
out.parent.mkdir(parents=True, exist_ok=True)
rate, secs = 44100, 0.45
with wave.open(str(out), "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(rate)
    for i in range(int(rate * secs)):
        t = i / rate
        s = (1 if math.sin(2 * math.pi * 415 * t) > 0 else -1) + (
            1 if math.sin(2 * math.pi * 523 * t) > 0 else -1
        )
        env = min(1.0, t * 40.0) * min(1.0, (secs - t) * 20.0)
        w.writeframes(struct.pack("<h", int(s * 0.22 * env * 32767)))
print("ok  ", out)
