"""F0-2-D correctness fixtures (synthetic; expected values by construction)."""
import hashlib, json, sys
import numpy as np, soundfile as sf

out = sys.argv[1]
def amp(db): return 10 ** (db / 20)
def tone(n, rate, db=-20.0, hz=1000.0, phase=0.0, start=0):
    t = (np.arange(n) + start) / rate
    return amp(db) * np.sin(2 * np.pi * hz * t + phase)
def stereo(x): return np.stack([x, x], 1)
def program(parts, rate):
    xs, pos = [], 0
    for seconds, db in parts:
        n = int(round(seconds * rate))
        xs.append(tone(n, rate, db, start=pos)); pos += n
    return np.concatenate(xs)

fixtures = []
def write(name, data, rate, fmt, subtype, note, **kw):
    path = f"{out}/{name}"
    sf.write(path, data.astype(np.float32 if subtype == 'FLOAT' else np.float64), rate, format=fmt, subtype=subtype, **kw)
    raw = open(path, 'rb').read()
    fixtures.append({"file": name, "rate": rate, "channels": data.shape[1] if data.ndim > 1 else 1,
                     "frames": int(len(data)), "format": fmt, "subtype": subtype, "note": note,
                     "bytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest()})

r = 48000
write("Q1_ebu3341_case5_48k24.flac", stereo(program([(20, -26), (20.1, -20), (20, -26)], r)), r, "FLAC", "PCM_24", "EBU Tech 3341 case 5: -23.0 LUFS")
write("Q1m_ebu3341_case5_48k.mp3", stereo(program([(20, -26), (20.1, -20), (20, -26)], r)), r, "MP3", "MPEG_LAYER_III", "Q1 as MP3 CBR", bitrate_mode="CONSTANT", compression_level=0.2)
write("Q1o_ebu3341_case5_48k.opus", stereo(program([(20, -26), (20.1, -20), (20, -26)], r)), r, "OGG", "OPUS", "Q1 as Opus", compression_level=0.5)
write("Q2_ebu3342_case4_48k24.flac", stereo(program([(20, -50), (20, -35), (20, -20), (20, -35), (20, -50)], r)), r, "FLAC", "PCM_24", "EBU Tech 3342 case 4: LRA 15 LU")
r = 44100
x = tone(10 * r, r)
write("Q3_antiphase_44k16.flac", np.stack([x, -x], 1), r, "FLAC", "PCM_16", "L = -R, 1 kHz -20 dBFS: -20 LUFS; mono downmix cancels")
x = 0.95 * np.sin(2 * np.pi * (r / 4) * np.arange(10 * r) / r + np.pi / 4)
write("Q4_truepeak_fs4_44k24.flac", stereo(x), r, "FLAC", "PCM_24", "fs/4 at 45 deg: sample peak 0.672, true peak 0.95 (-0.45 dBTP)")
q5 = np.concatenate([np.zeros(2 * r), tone(5 * r, r), np.zeros(int(1.5 * r))])
write("Q5_silence_2s_5s_1p5s_44k16.flac", stereo(q5), r, "FLAC", "PCM_16", "leading 2.000 s, trailing 1.500 s digital silence")
write("Q5m_silence_44k.mp3", stereo(q5), r, "MP3", "MPEG_LAYER_III", "Q5 as MP3 (encoder delay/padding)", bitrate_mode="CONSTANT", compression_level=0.2)
n = 3 * r
fade = amp(-20 - 60 * np.arange(n) / n) * np.sin(2 * np.pi * 1000 * (np.arange(n) + 3 * r) / r)
q6 = np.concatenate([tone(3 * r, r), fade, np.zeros(r)])
write("Q6_fadeout_44k24.flac", stereo(q6), r, "FLAC", "PCM_24", "3 s -20 dBFS, 3 s fade 60 dB, 1 s zeros")
q7 = tone(5 * r, r, db=-3)
q7[r:r + 10] = [1.25, -1.1, 0.9, 1.3, -1.4, 0.2, 1.05, -1.2, 0.5, 1.1]
write("Q7_over0dbfs_float_44k.wav", stereo(q7), r, "WAV", "FLOAT", "float WAV with samples up to 1.4 (+2.92 dBFS)")
r = 48000
six = np.zeros((10 * r, 6)); six[:, 4] = tone(10 * r, r)
write("Q8_51_surround_only_48k24.flac", six, r, "FLAC", "PCM_24", "5.1, 1 kHz -20 dBFS on BL only: weight 1.41 -> -21.52 LUFS")
six = np.zeros((10 * r, 6)); six[:, 3] = tone(10 * r, r)
write("Q9_51_lfe_only_48k24.flac", six, r, "FLAC", "PCM_24", "5.1, tone on LFE only: excluded -> below gate")
json.dump(fixtures, open(f"{out}/QFIXTURES.json", "w"), indent=1)
print(len(fixtures), "fixtures")
