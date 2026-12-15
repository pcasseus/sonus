// Sonus 1.7 AutoLyrics, AL3: the on-device speech recogniser.
//
// A thin, engine-specific layer over whisper.cpp (MIT; vendored under
// third_party/whisper.cpp, CPU only). It takes 16 kHz mono float PCM that
// the app decoded on the device and returns what was recognised as UTF-8
// JSON. Nothing here reads files other than the model, opens a network
// connection or writes anything.
//
// Plain C++ with no JNI, so the same code is built and tested on the
// development computer (tool/autolyrics_asr_host) and in the Android app
// (sonus_asr_jni.cpp).
#pragma once

#include <atomic>
#include <cstdint>
#include <string>

namespace sonus_asr {

// Recognition settings. The defaults are the ones the AL0 host study
// measured (whisper-cli with `-l en -ojf -dtw small.en -nfa`, beam 5), so
// the thresholds calibrated there keep their meaning.
struct Options {
    int threads = 4;
    std::string language = "en";
    // A whisper.cpp DTW alignment-heads preset name ("small.en", "base.en",
    // "tiny.en", ...) or empty for no DTW word timing.
    std::string dtw_preset = "small.en";
    int beam_size = 5;
};

// The values are the status byte WhisperNative.kt reads; never renumber.
enum class Status {
    ok = 0,
    // Stopped through the cancel flag. Nothing recognised is returned.
    cancelled = 1,
    // The model could not be loaded (missing, unreadable or not a model).
    model_error = 2,
    // Bad input (no samples, unknown DTW preset).
    invalid_argument = 3,
    // The engine failed while running.
    engine_error = 4,
};

struct Result {
    Status status = Status::engine_error;
    // For Status::ok: the transcript as JSON (see sonus_asr.cpp). Otherwise
    // a short, plain-text reason with no user data in it.
    std::string payload;
};

// The engine and version recorded with every result.
const char* engine_label();

// Recognises [n_samples] of 16 kHz mono PCM in [-1, 1]. [cancel] is read
// between and during the engine's units of work; once it is true the
// engine stops and the result is Status::cancelled. The model is loaded
// for this call only and released before it returns.
Result transcribe(const char* model_path,
                  const float* samples,
                  int64_t n_samples,
                  const Options& options,
                  const std::atomic<bool>* cancel);

// Escapes [text] for a JSON string. Bytes that are not valid UTF-8 become
// U+FFFD, so the result is always valid UTF-8. Exposed for the host test.
std::string json_escape(const std::string& text);

}  // namespace sonus_asr
