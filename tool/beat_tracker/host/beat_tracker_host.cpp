// Sonus 1.7 Fusion: host harness for the beat tracker port.
//
// usage: beat_tracker_host <weights.sbtw> <spect.f32> <frames> <out_dir> [threads] [--stages]
//        beat_tracker_host track <weights.sbtw> <pcm22050.f32> <out.json> [threads] [--no-refine]
//        beat_tracker_host spect <weights.sbtw> <pcm22050.f32> <out.f32>
// Reads frames x 128 float32 (time-major), writes <out_dir>/beat.f32,
// downbeat.f32 and, with --stages, one <stage>.f32 per debug stage. Prints
// the compute time.
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "beat_tracker.h"

static bool write_f32(const std::string& path, const std::vector<float>& v) {
    FILE* f = std::fopen(path.c_str(), "wb");
    if (!f) return false;
    const bool ok = std::fwrite(v.data(), sizeof(float), v.size(), f) == v.size();
    std::fclose(f);
    return ok;
}

static std::vector<float> read_f32(const char* path) {
    std::vector<float> v;
    FILE* f = std::fopen(path, "rb");
    if (!f) return v;
    std::fseek(f, 0, SEEK_END);
    const long size = std::ftell(f);
    std::fseek(f, 0, SEEK_SET);
    v.resize(static_cast<size_t>(size) / sizeof(float));
    if (std::fread(v.data(), sizeof(float), v.size(), f) != v.size()) v.clear();
    std::fclose(f);
    return v;
}

static int whole_song(int argc, char** argv) {
    const bool track_mode = std::strcmp(argv[1], "track") == 0;
    std::string error;
    sonus_beat::Model* model = sonus_beat::load(argv[2], &error);
    if (!model) { std::fprintf(stderr, "load: %s\n", error.c_str()); return 65; }
    const std::vector<float> pcm = read_f32(argv[3]);
    if (pcm.empty()) { std::fprintf(stderr, "cannot read %s\n", argv[3]); return 66; }
    int status = 0;
    auto t0 = std::chrono::steady_clock::now();
    if (!track_mode) {
        std::vector<float> spect;
        if (!sonus_beat::spectrogram(model, pcm.data(), pcm.size(), &spect, &error)) status = 70;
        else write_f32(argv[4], spect);
    } else {
        sonus_beat::Track t;
        const int threads = argc > 5 ? std::atoi(argv[5]) : 1;
        const bool refine = !(argc > 6 && std::strcmp(argv[6], "--no-refine") == 0);
        if (!sonus_beat::track(model, pcm.data(), pcm.size(), threads, nullptr, &t, &error, refine)) {
            status = 70;
        } else {
            const long long ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                std::chrono::steady_clock::now() - t0).count();
            FILE* f = std::fopen(argv[4], "wb");
            if (!f) { status = 73; }
            else {
                std::fprintf(f, "{\"computeMs\": %lld, \"threads\": %d, \"frames\": %d, \"beats\": [", ms, threads, t.frames);
                for (size_t i = 0; i < t.beats.size(); ++i) std::fprintf(f, "%s%.4f", i ? ", " : "", t.beats[i]);
                std::fprintf(f, "], \"downbeats\": [");
                for (size_t i = 0; i < t.downbeats.size(); ++i) std::fprintf(f, "%s%.4f", i ? ", " : "", t.downbeats[i]);
                std::fprintf(f, "]}\n");
                std::fclose(f);
                std::printf("compute_ms=%lld beats=%zu downbeats=%zu\n", ms, t.beats.size(), t.downbeats.size());
            }
        }
    }
    if (status == 70) std::fprintf(stderr, "error: %s\n", error.c_str());
    sonus_beat::free_model(model);
    return status;
}

int main(int argc, char** argv) {
    if (argc >= 5 && (std::strcmp(argv[1], "track") == 0 || std::strcmp(argv[1], "spect") == 0)) {
        return whole_song(argc, argv);
    }
    if (argc < 5) {
        std::fprintf(stderr, "usage: %s weights spect.f32 frames out_dir [threads] [--stages]\n", argv[0]);
        return 64;
    }
    const int frames = std::atoi(argv[3]);
    const std::string out_dir = argv[4];
    const int threads = argc > 5 ? std::atoi(argv[5]) : 1;
    const bool stages = argc > 6 && std::strcmp(argv[6], "--stages") == 0;

    std::vector<float> spect(static_cast<size_t>(frames) * sonus_beat::kMelBands);
    FILE* f = std::fopen(argv[2], "rb");
    if (!f || std::fread(spect.data(), sizeof(float), spect.size(), f) != spect.size()) {
        std::fprintf(stderr, "cannot read %d frames from %s\n", frames, argv[2]);
        return 66;
    }
    std::fclose(f);

    std::string error;
    auto t0 = std::chrono::steady_clock::now();
    sonus_beat::Model* model = sonus_beat::load(argv[1], &error);
    if (!model) { std::fprintf(stderr, "load: %s\n", error.c_str()); return 65; }
    auto t1 = std::chrono::steady_clock::now();
    sonus_beat::ChunkResult result;
    if (!sonus_beat::predict_chunk(model, spect.data(), frames, threads, stages, &result, &error)) {
        std::fprintf(stderr, "predict: %s\n", error.c_str());
        sonus_beat::free_model(model);
        return 70;
    }
    auto t2 = std::chrono::steady_clock::now();
    write_f32(out_dir + "/beat.f32", result.beat);
    write_f32(out_dir + "/downbeat.f32", result.downbeat);
    for (const auto& [name, values] : result.stages) write_f32(out_dir + "/" + name + ".f32", values);
    sonus_beat::free_model(model);
    std::printf("load_ms=%lld compute_ms=%lld threads=%d frames=%d\n",
                static_cast<long long>(std::chrono::duration_cast<std::chrono::milliseconds>(t1 - t0).count()),
                static_cast<long long>(std::chrono::duration_cast<std::chrono::milliseconds>(t2 - t1).count()),
                threads, frames);
    return 0;
}
