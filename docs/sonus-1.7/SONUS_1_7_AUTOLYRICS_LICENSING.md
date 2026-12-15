# Sonus 1.7 — AutoLyrics licensing: whisper.cpp and Whisper `small.en` (O1, O8, O9)

Research only, 2026-12-14. No code, no model download, no upload. Not legal advice.
Source checked: ggml-org/whisper.cpp master `c331e9ca30b5` (2026-12-11), plus the OpenAI
Whisper repository and the Hugging Face model repositories.

## 1. Verdict

A **CPU-only** Android build of whisper.cpp and the `small.en` weights are under permissive
licences (MIT). Nothing GPL or LGPL is compiled in (`src/`, `ggml/` and `include/` were searched).
Commercial use, closed-source APK distribution and redistribution of the weights (including
self-hosting) are permitted. **The obligation is to show the copyright and licence notices.**
O1's licence condition is therefore met, subject to the build configuration in §3.

## 2. Components

| Component | Licence | Obligation | Source |
|---|---|---|---|
| whisper.cpp and the vendored ggml | MIT, "Copyright (c) 2023-2026 The ggml authors" | Notice + MIT text | github.com/ggml-org/whisper.cpp/blob/master/LICENSE |
| YaRN RoPE code in `ggml/src/ggml-cpu/ops.cpp` (always compiled into the CPU backend) | MIT, "Copyright (c) 2023 Jeffrey Quesnelle and Bowen Peng" | Notice + MIT text | same file; upstream github.com/jquesnelle/yarn |
| llamafile sgemm | MIT, Mozilla Foundation | Only if `GGML_LLAMAFILE=ON` (default OFF) | `ggml/CMakeLists.txt` |
| KleidiAI glue / library | MIT (Arm) / Apache-2.0 | Only if `GGML_CPU_KLEIDIAI=ON` (default OFF) | github.com/ARM-software/kleidiai |
| BLAS, Vulkan and other GPU backends | — | Not built (defaults OFF; the official Android example is CPU-only) | `examples/whisper.android/.../CMakeLists.txt` |
| OpenMP (`GGML_OPENMP` default ON) → NDK `libomp` | Apache-2.0 WITH LLVM-exception | Probably none; **unverified** for the exact NDK link | `ggml/CMakeLists.txt` |
| Whisper model weights (`small.en`) | MIT, "Copyright (c) 2022 OpenAI" ("Whisper's code and model weights are released under the MIT License") | Notice + MIT text | github.com/openai/whisper LICENSE and README |
| `ggml-small.en.bin` (ggerganov/whisper.cpp on Hugging Face) | `license: mit` | As above | huggingface.co/ggerganov/whisper.cpp |

**Discrepancy:** the Hugging Face card `openai/whisper-small.en` says Apache-2.0. OpenAI's own
repository says MIT and is treated as authoritative; both permit commercial use.

## 3. Build configuration (when AL3 is implemented)

CPU-only, matching the official Android example: BLAS, Vulkan, LLAMAFILE and KleidiAI **off**.
Set `GGML_OPENMP=OFF` (or inspect the built `.so`) so that no extra runtime is linked. Any
change to these flags must re-run this licence check.

## 4. Notices for an in-app "Open-source licences" screen

1. "Copyright (c) 2023-2026 The ggml authors" + MIT text.
2. "Copyright (c) 2022 OpenAI" + MIT text (Whisper model).
3. "Copyright (c) 2023 Jeffrey Quesnelle and Bowen Peng" + MIT text.

Ship the full MIT text including the warranty disclaimer. Show the model notice in the app even
though the model is downloaded separately.

## 5. The model file (O9 on-demand download)

- Size **487,614,201 bytes** (~465 MiB).
- SHA-256 `c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d` (Hugging Face LFS
  pointer). SHA-1 `db8a495a91d927739e50b3fc1cc4c6b8f6c2d022` (whisper.cpp `models/README.md`;
  not confirmed against the current file, since that would need the download).
- The download must verify size and SHA-256 before the model is used, and must use a URL
  pinned to a specific commit, never `main`.
- **Hosting options:**
  - Hugging Face directly: free, but subject to rate limits (`/resolve/`: 3,000 requests per 5
    minutes per IP, anonymous), terms that allow removal at any time, a third-party repository,
    and Hugging Face seeing users' IP addresses. No token may be embedded in the APK.
  - Self-hosting: permitted by MIT; stable and private, but a hosting service and possibly a
    recurring cost. **This needs the owner's decision** (recurring costs are gated).
- The download needs explicit consent, Wi-Fi by default, and a free-space check (§ product, O9).

## 6. Model-card caveats relevant to lyrics

- Trained and evaluated for speech, not singing; there is no accuracy claim for music.
- Can output text that was never spoken and repetitive text, likely over instrumental passages.
- Recommended against high-risk use; English only (`.en`).
- These support the AL5 wording ("AI-generated · May contain errors") and the existing gates.

## 7. Open risks

1. The Apache/MIT mismatch on the Hugging Face card (follow OpenAI's MIT).
2. SHA-1 unconfirmed; SHA-256 plus size are the pinned values.
3. ~~The NDK's OpenMP and C++ runtime linkage is to be inspected in the first AL3 build.~~ Checked in
   the first AL3 build (2026-12-15, NDK 28.2): `libsonus_asr.so` needs only `liblog`, `libm`, `libdl`
   and `libc`; no OpenMP runtime is linked (`GGML_OPENMP=OFF`), and the C++ runtime is LLVM libc++
   linked statically (Apache-2.0 WITH LLVM-exception, no notice required for binaries). See
   `SONUS_1_7_AUTOLYRICS_AL3_ENGINE.md` section 7.
4. Hugging Face availability and limits can change.
5. Copyright in the transcribed lyrics themselves is separate from these licences; generated
   lyrics stay device-local (O5).
