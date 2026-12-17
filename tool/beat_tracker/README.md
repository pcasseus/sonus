# Beat tracker tooling (Sonus 1.7 Fusion)

Research and verification tools for the on-device beat tracker
(`android/app/src/main/cpp/beat_tracker`, a ggml port of the small Beat This!
model). Nothing here ships in the app. Background: `docs/sonus-1.7/SONUS_1_7_BEAT_TRACKER.md`.

## Convert the weights

Runs in the research environment (`C:\Projects\Sonus\research\fusion-eval\venv`, versions in its
`requirements-lock.txt`; Beat This! at `b95c8ab0c58c2d9fcfd40508ae8dffbc05ac4f5c`). Set `TORCH_HOME`
to `C:\Projects\Sonus\research\fusion-eval\torch_home` so the checkpoint stays in the workspace.

```
python -I tool/beat_tracker/convert_beat_this.py small0 <out>/small0-f16.sbtw --f16
python -I tool/beat_tracker/convert_beat_this.py small0 <out>/small0-f32.sbtw --reference <clip.wav> <ref-dir>
```

`--reference` also dumps PyTorch's tensors after every stage of one 30 s chunk.

## Build the host harness (Windows, MSVC)

From a "x64 Native Tools" prompt (or after `vcvars64.bat`), with the Android SDK's CMake 3.22.1
and Ninja on `PATH`:

```
cmake -S tool/beat_tracker/host -B <build-dir> -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl
cmake --build <build-dir> --target beat_tracker_host
```

Keep `<build-dir>` outside the repository. Modes:

- `beat_tracker_host <weights> <spect.f32> <frames> <out-dir> [threads] [--stages]`: one chunk,
  logits and (with `--stages`) every stage, for comparison with `--reference`.
- `beat_tracker_host spect <weights> <pcm22050.f32> <out.f32>`: the log-mel front end.
- `beat_tracker_host track <weights> <pcm22050.f32> <out.json> [threads]`: the whole song.
