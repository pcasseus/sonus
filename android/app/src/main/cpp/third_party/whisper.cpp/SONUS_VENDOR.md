# whisper.cpp, vendored for Sonus AutoLyrics (AL3)

- Upstream: https://github.com/ggml-org/whisper.cpp, tag **v1.9.6**
  (commit `00c1630c14fc8fc187aa4c5ae3975d81ac2e6517`, released 2026-11-23).
- Source archive: `https://github.com/ggml-org/whisper.cpp/archive/refs/tags/v1.9.6.tar.gz`,
  SHA-256 `7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445`.
- Licence: MIT (`LICENSE`, "Copyright (c) 2023-2026 The ggml authors"). The CPU backend also
  contains MIT code "Copyright (c) 2023 Jeffrey Quesnelle and Bowen Peng" (YaRN,
  `ggml/src/ggml-cpu/ops.cpp`). Both notices are shown in the app's licences page
  (`lib/core/lyrics/auto_lyrics/engine/auto_lyrics_engine_licenses.dart`).

## What was kept

Unmodified copies of: `LICENSE`, `AUTHORS`, `CMakeLists.txt`, `cmake/`, `include/`, `src/`
and `ggml/` (`CMakeLists.txt`, `cmake/`, `include/`, `src/`).

## What was removed (never built for Sonus)

- `src/coreml`, `src/openvino`, `src/vitisai`.
- Every non-CPU ggml backend: `ggml/src/ggml-{blas,cann,cuda,et,hexagon,hip,metal,musa,
  opencl,openvino,rpc,sycl,virtgpu,vulkan,webgpu,zdnn,zendnn}`.
- Examples, tests, bindings, models, samples, scripts and CI files.

No upstream file was edited. The build flags (CPU only, no OpenMP, llamafile or KleidiAI) are
in `../../whisper_build_flags.cmake`. Changing them means repeating the licence review
(`docs/sonus-1.7/SONUS_1_7_AUTOLYRICS_LICENSING.md`).
