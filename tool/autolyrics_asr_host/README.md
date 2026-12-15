# AutoLyrics recogniser: host test harness (AL3)

Builds the app's recogniser layer (`android/app/src/main/cpp/sonus_asr.cpp`) and the vendored
whisper.cpp for the development computer, with the same CPU-only flags as the app
(`android/app/src/main/cpp/whisper_build_flags.cmake`), so the layer can be checked without a phone.
Nothing here ships in the app, and nothing reads the network.

## Build (Windows, MSVC)

From a "x64 Native Tools" prompt (or after `vcvars64.bat`), with the Android SDK's CMake and Ninja:

```
cmake -S tool/autolyrics_asr_host -B <build-dir> -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl
cmake --build <build-dir> --target sonus_asr_host
```

Keep `<build-dir>` outside the repository.

## Checks

Input WAVs must be 16 kHz, mono, 16-bit PCM. Use research audio, never the owner's library.

| Command | Passes when |
|---|---|
| `sonus_asr_host escape` | JSON escaping keeps valid UTF-8 and replaces invalid bytes |
| `sonus_asr_host precancel <model> <wav>` | a run cancelled before it starts returns at once, loading nothing |
| `sonus_asr_host badmodel <not-a-model> <wav>` | a file that is not a model is reported as a model error |
| `sonus_asr_host cancel <model> <wav> <ms> [threads]` | a run cancelled after `<ms>` stops within 2 s and returns no transcript |
| `sonus_asr_host run <model> <wav> <out.json> [threads]` | the transcript JSON is written |

The integrity check (size and SHA-256 before loading) is in the app's Kotlin layer and is unit-tested
on the JVM (`AsrModelVerifierTest`, `AsrTranscriptionRunTest`).
