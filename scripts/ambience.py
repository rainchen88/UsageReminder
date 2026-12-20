"""Generate original looping, low-volume noise beds without downloading audio."""
import array
import math
import pathlib
import random
import sys
import wave

rng = random.Random(32)
rate = 16000
for theme, smooth in [('rain', .42), ('forest', .96), ('cafe', .88)]:
    samples = array.array('h')
    low = 0
    for i in range(rate * 12):
        t = i / rate
        low = smooth * low + (1-smooth) * rng.uniform(-1, 1)
        sound = low * (1 + .24 * math.sin(t * math.pi / 3)) / math.sqrt(1-smooth)
        if theme == 'forest':
            phase = t % 4
            sound += .12 * math.exp(-100 * (phase-.3)**2) * math.sin(2*math.pi*(1400+500*phase)*phase)
        elif theme == 'cafe':
            phase = t % 3
            sound += .09 * math.sin(2*math.pi*760*phase) * math.exp(-phase*11)
        fade = min(1, t*20, (12-t)*20)
        samples.append(int(8000*sound*fade))
    with wave.open(str(pathlib.Path(sys.argv[1]) / (theme+'.wav')), 'wb') as out:
        out.setparams((1,2,rate,0,'NONE',''))
        out.writeframes(samples.tobytes())
