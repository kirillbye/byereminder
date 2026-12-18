from pathlib import Path
import math, wave, struct
base = Path('ByeReminder/Resources')
rate = 44100
for name, notes in [('Chime',[784,1174.66]),('Pulse',[554.37,554.37,830.61]),('Ripple',[659.25,830.61,987.77,1318.51])]:
    frames = bytearray()
    for i in range(int(rate*(1.3+len(notes)*.17))):
        x = i/rate
        sample = 0
        for j,hz in enumerate(notes):
            t=x-j*.17
            if t > 0:
                u=math.tau*t*hz
                sample += min(1,t/.009)*math.exp(-5*t)*(math.sin(u)+.14*math.sin(2.003*u))
        frames.extend(struct.pack('<h',int(15000*sample)))
    with wave.open(str(base/(name+'.wav')),'wb') as out:
        out.setparams((1,2,rate,0,'NONE','not compressed'))
        out.writeframes(frames)
