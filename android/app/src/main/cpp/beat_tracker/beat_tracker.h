// Sonus 1.7 Fusion: on-device beat and downbeat tracking, a ggml port of
// the "small" Beat This! model (CPJKU, MIT code and weights; see
// docs/sonus-1.7/SONUS_1_7_BEAT_TRACKER.md). CPU only, on the ggml that is
// already vendored with whisper.cpp.
//
// Input: a log-mel spectrogram (22050 Hz, 128 mel bands, 50 frames per
// second), time-major. Output: per-frame beat and downbeat logits. Picking
// beats from the logits, and splitting a whole song into chunks, are done
// by the caller.
#pragma once

#include <atomic>
#include <cstddef>
#include <string>
#include <vector>

namespace sonus_beat {

struct Model;

// Loads a weights file written by tool/beat_tracker/convert_beat_this.py.
// Null with [error] set when the file is missing, malformed or of another
// version.
Model* load(const std::string& path, std::string* error);
void free_model(Model* model);

// The largest chunk the model takes, in frames (30 s).
constexpr int kChunkFrames = 1500;
constexpr int kMelBands = 128;

struct ChunkResult {
    std::vector<float> beat;      // logits, one per frame
    std::vector<float> downbeat;  // logits, one per frame
    // Filled only when debug stages were requested: name -> values, in the
    // PyTorch reference's memory order.
    std::vector<std::pair<std::string, std::vector<float>>> stages;
};

// The spectrogram front end (Beat This! LogMelSpect): mono PCM at
// kSampleRate -> frames x kMelBands log-mel, time-major.
constexpr int kSampleRate = 22050;
constexpr int kFftSize = 1024;
constexpr int kHop = 441;  // 50 frames per second
constexpr double kFramesPerSecond = 50.0;
bool spectrogram(const Model* model, const float* pcm, size_t samples,
                 std::vector<float>* spect, std::string* error);

struct Track {
    std::vector<double> beats;      // seconds
    std::vector<double> downbeats;  // seconds, each also a beat
    int frames = 0;
};

// The whole pipeline for one recording: spectrogram, 30 s chunks with
// 6-frame borders (the earlier chunk wins where they overlap), peaks above
// probability 0.5 within +/-70 ms, downbeats moved to their nearest beat.
// Checks [cancel] between chunks; a cancelled run returns false with
// error "cancelled". With [refine] (Sonus's addition to Beat This!), each
// single-frame peak moves by a parabola through its logit and its two
// neighbours (at most half a frame), so times are not on the 20 ms grid.
bool track(Model* model, const float* pcm, size_t samples, int threads,
           const std::atomic<bool>* cancel, Track* out, std::string* error,
           bool refine = true);

// Runs one chunk of [frames] (1..kChunkFrames) frames of [spect]
// (frames x kMelBands, time-major). False with [error] set on failure.
bool predict_chunk(Model* model, const float* spect, int frames, int threads,
                   bool debug_stages, ChunkResult* out, std::string* error);

}  // namespace sonus_beat
