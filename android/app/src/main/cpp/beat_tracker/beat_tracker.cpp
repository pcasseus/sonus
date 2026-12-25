// Sonus 1.7 Fusion: see beat_tracker.h.
#include "beat_tracker.h"

#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <memory>
#include <unordered_map>

#include "ggml-alloc.h"
#include "ggml-backend.h"
#include "ggml-cpu.h"
#include "ggml.h"

namespace sonus_beat {
namespace {

constexpr uint32_t kVersion = 1;
constexpr int kHeadDim = 32;
constexpr float kRopeBase = 10000.0f;
// RMSNorm in the model is x / max(|x|, 1e-12) * sqrt(d): effectively no epsilon.
constexpr float kNormEps = 1e-12f;
constexpr int kGraphSize = 4096;
constexpr double kPi = 3.14159265358979323846;

struct File {
    FILE* f = nullptr;
    explicit File(const std::string& path) { f = std::fopen(path.c_str(), "rb"); }
    ~File() { if (f) std::fclose(f); }
    template <typename T> bool read(T* v, size_t n = 1) {
        return std::fread(v, sizeof(T), n, f) == n;
    }
};

}  // namespace

struct Model {
    ggml_backend_t backend = nullptr;
    ggml_context* ctx = nullptr;
    ggml_backend_buffer_t buffer = nullptr;
    std::unordered_map<std::string, ggml_tensor*> tensors;
    int layers = 0;
    std::vector<float> mel_fb;  // (kFftSize / 2 + 1) x kMelBands

    ggml_tensor* t(const std::string& name) const {
        auto it = tensors.find(name);
        return it == tensors.end() ? nullptr : it->second;
    }

    ~Model() {
        if (buffer) ggml_backend_buffer_free(buffer);
        if (ctx) ggml_free(ctx);
        if (backend) ggml_backend_free(backend);
    }
};

Model* load(const std::string& path, std::string* error) {
    File file(path);
    if (!file.f) { *error = "cannot open weights"; return nullptr; }
    char magic[4];
    uint32_t version = 0, count = 0;
    if (!file.read(magic, 4) || std::memcmp(magic, "SBTW", 4) != 0 ||
        !file.read(&version) || !file.read(&count)) {
        *error = "not a beat-tracker weights file"; return nullptr;
    }
    if (version != kVersion) { *error = "unsupported weights version"; return nullptr; }
    if (count == 0 || count > 1024) { *error = "bad tensor count"; return nullptr; }

    auto model = std::make_unique<Model>();
    ggml_init_params params = {count * ggml_tensor_overhead(), nullptr, true};
    model->ctx = ggml_init(params);
    if (!model->ctx) { *error = "ggml_init failed"; return nullptr; }

    struct Pending { ggml_tensor* tensor; long offset; };
    std::vector<Pending> pending;
    for (uint32_t i = 0; i < count; ++i) {
        uint32_t name_len = 0, type = 0, dims = 0;
        if (!file.read(&name_len) || name_len == 0 || name_len > 256) {
            *error = "bad tensor name"; return nullptr;
        }
        std::string name(name_len, '\0');
        int64_t ne[4] = {1, 1, 1, 1};
        if (!file.read(name.data(), name_len) || !file.read(&type) || !file.read(&dims) ||
            type > 1 || dims < 1 || dims > 4 || !file.read(ne, dims)) {
            *error = "bad tensor header: " + name; return nullptr;
        }
        for (uint32_t d = 0; d < dims; ++d) {
            if (ne[d] < 1 || ne[d] > (1 << 20)) { *error = "bad tensor size: " + name; return nullptr; }
        }
        const ggml_type gtype = type == 1 ? GGML_TYPE_F16 : GGML_TYPE_F32;
        ggml_tensor* tensor = ggml_new_tensor(model->ctx, gtype, static_cast<int>(dims), ne);
        ggml_set_name(tensor, name.c_str());
        model->tensors[name] = tensor;
        pending.push_back({tensor, std::ftell(file.f)});
        if (std::fseek(file.f, static_cast<long>(ggml_nbytes(tensor)), SEEK_CUR) != 0) {
            *error = "truncated weights"; return nullptr;
        }
    }
    model->backend = ggml_backend_cpu_init();
    if (!model->backend) { *error = "no CPU backend"; return nullptr; }
    model->buffer = ggml_backend_alloc_ctx_tensors(model->ctx, model->backend);
    if (!model->buffer) { *error = "cannot allocate weights"; return nullptr; }
    std::vector<char> data;
    for (const auto& p : pending) {
        data.resize(ggml_nbytes(p.tensor));
        if (std::fseek(file.f, p.offset, SEEK_SET) != 0 || !file.read(data.data(), data.size())) {
            *error = "truncated weights"; return nullptr;
        }
        ggml_backend_tensor_set(p.tensor, data.data(), 0, data.size());
    }
    while (model->t("layer" + std::to_string(model->layers) + ".attn.qkv")) ++model->layers;
    for (const char* required : {"stem.in_scale", "stem.conv.w", "frontend.linear.w", "norm", "head.w"}) {
        if (!model->t(required)) { *error = std::string("missing tensor ") + required; return nullptr; }
    }
    if (model->layers == 0) { *error = "no transformer layers"; return nullptr; }
    ggml_tensor* fb = model->t("mel.fb");
    if (!fb || fb->type != GGML_TYPE_F32 || fb->ne[0] != kMelBands || fb->ne[1] != kFftSize / 2 + 1) {
        *error = "missing or bad mel filterbank"; return nullptr;
    }
    model->mel_fb.resize(ggml_nelements(fb));
    ggml_backend_tensor_get(fb, model->mel_fb.data(), 0, ggml_nbytes(fb));
    return model.release();
}

void free_model(Model* model) { delete model; }

namespace {

struct Builder {
    const Model& m;
    ggml_context* ctx;
    std::unordered_map<int, ggml_tensor*> positions;  // sequence length -> 0..n-1

    ggml_tensor* w(const std::string& name) const { return m.t(name); }

    ggml_tensor* pos(int n) {
        auto it = positions.find(n);
        if (it != positions.end()) return it->second;
        ggml_tensor* p = ggml_new_tensor_1d(ctx, GGML_TYPE_I32, n);
        ggml_set_input(p);
        positions[n] = p;
        return p;
    }

    ggml_tensor* rms(ggml_tensor* x, ggml_tensor* gamma) {
        return ggml_mul(ctx, ggml_rms_norm(ctx, x, kNormEps), gamma);
    }

    ggml_tensor* linear(ggml_tensor* x, const std::string& weight, const std::string& bias = "") {
        ggml_tensor* y = ggml_mul_mat(ctx, w(weight), x);
        return bias.empty() ? y : ggml_add(ctx, y, w(bias));
    }

    // x: [C, N, B] -> [C, N, B]; gated multi-head attention with rotary
    // positions along N (Beat This! roformer.Attention).
    ggml_tensor* attention(ggml_tensor* x, const std::string& p) {
        const int64_t C = x->ne[0], N = x->ne[1], B = x->ne[2];
        const int64_t H = C / kHeadDim, D = kHeadDim;
        ggml_tensor* h = rms(x, w(p + ".norm"));
        ggml_tensor* qkv = ggml_mul_mat(ctx, w(p + ".qkv"), h);  // [3HD, N, B]
        auto part = [&](int i) {
            ggml_tensor* v = ggml_view_4d(ctx, qkv, D, H, N, B,
                                          D * qkv->nb[0], qkv->nb[1], qkv->nb[2],
                                          i * H * D * qkv->nb[0]);
            return ggml_cont(ctx, v);  // [D, H, N, B]
        };
        ggml_tensor* q = part(0);
        ggml_tensor* k = part(1);
        ggml_tensor* v = part(2);
        ggml_tensor* positions = pos(static_cast<int>(N));
        q = ggml_rope_ext(ctx, q, positions, nullptr, D, 0, 0, kRopeBase, 1.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        k = ggml_rope_ext(ctx, k, positions, nullptr, D, 0, 0, kRopeBase, 1.0f, 0.0f, 1.0f, 0.0f, 0.0f);
        q = ggml_permute(ctx, q, 0, 2, 1, 3);  // [D, N, H, B]
        k = ggml_cont(ctx, ggml_permute(ctx, k, 0, 2, 1, 3));
        v = ggml_cont(ctx, ggml_permute(ctx, v, 0, 2, 1, 3));
        ggml_tensor* out = ggml_flash_attn_ext(ctx, q, k, v, nullptr,
                                               1.0f / std::sqrt(static_cast<float>(D)), 0.0f, 0.0f);
        // out: [D, H, N, B]; gate each head.
        ggml_tensor* gates = ggml_sigmoid(ctx, linear(h, p + ".gates.w", p + ".gates.b"));  // [H, N, B]
        out = ggml_mul(ctx, out, ggml_reshape_4d(ctx, gates, 1, H, N, B));
        out = ggml_reshape_3d(ctx, out, D * H, N, B);
        return ggml_mul_mat(ctx, w(p + ".out"), out);
    }

    ggml_tensor* feed_forward(ggml_tensor* x, const std::string& p) {
        ggml_tensor* h = rms(x, w(p + ".norm"));
        h = ggml_gelu_erf(ctx, linear(h, p + ".w1", p + ".b1"));
        return linear(h, p + ".w2", p + ".b2");
    }

    ggml_tensor* conv(ggml_tensor* x, const std::string& p, int stride_f) {
        ggml_tensor* kernel = w(p + ".w");
        ggml_tensor* y = ggml_conv_2d(ctx, kernel, x, 1, stride_f, 1, 0, 1, 1);
        y = ggml_add(ctx, y, ggml_reshape_4d(ctx, w(p + ".b"), 1, 1, y->ne[2], 1));
        return ggml_gelu_erf(ctx, y);
    }
};

void keep(ggml_tensor* t, const char* name, std::vector<ggml_tensor*>* stages) {
    if (!stages) return;
    ggml_set_name(t, name);
    ggml_set_output(t);
    stages->push_back(t);
}

}  // namespace

bool predict_chunk(Model* model, const float* spect, int frames, int threads,
                   bool debug_stages, ChunkResult* out, std::string* error) {
    if (!model || !spect || !out || frames < 1 || frames > kChunkFrames) {
        *error = "bad arguments"; return false;
    }
    const size_t meta = ggml_tensor_overhead() * kGraphSize + ggml_graph_overhead_custom(kGraphSize, false);
    ggml_init_params params = {meta, nullptr, true};
    ggml_context* ctx = ggml_init(params);
    if (!ctx) { *error = "ggml_init failed"; return false; }
    std::unique_ptr<ggml_context, decltype(&ggml_free)> ctx_guard(ctx, ggml_free);

    Builder b{*model, ctx, {}};
    std::vector<ggml_tensor*> stage_list;
    std::vector<ggml_tensor*>* stages = debug_stages ? &stage_list : nullptr;

    // Stem: per-band normalisation, then [T, F, 1] -> conv (4x3, stride 4 in F).
    ggml_tensor* input = ggml_new_tensor_2d(ctx, GGML_TYPE_F32, kMelBands, frames);  // [F, T]
    ggml_set_input(input);
    ggml_tensor* x = ggml_add(ctx, ggml_mul(ctx, input, b.w("stem.in_scale")), b.w("stem.in_shift"));
    x = ggml_cont(ctx, ggml_transpose(ctx, x));            // [T, F]
    x = ggml_reshape_4d(ctx, x, frames, kMelBands, 1, 1);  // [T, F, C=1, 1]
    x = b.conv(x, "stem.conv", 4);                         // [T, 32, 32, 1]
    keep(x, "stem", stages);

    for (int i = 0; i < 3; ++i) {
        const std::string p = "block" + std::to_string(i);
        // Across frequencies: [T, F, C] -> [C, F, T].
        ggml_tensor* f = ggml_cont(ctx, ggml_permute(ctx, x, 2, 1, 0, 3));
        f = ggml_add(ctx, f, b.attention(f, p + ".attnF"));
        f = ggml_add(ctx, f, b.feed_forward(f, p + ".ffF"));
        // Across time: [C, F, T] -> [C, T, F].
        ggml_tensor* t = ggml_cont(ctx, ggml_permute(ctx, f, 0, 2, 1, 3));
        t = ggml_add(ctx, t, b.attention(t, p + ".attnT"));
        t = ggml_add(ctx, t, b.feed_forward(t, p + ".ffT"));
        // Back to [T, F, C] for the convolution.
        x = ggml_cont(ctx, ggml_permute(ctx, t, 2, 0, 1, 3));
        if (stages) keep(x, (p + ".partial").c_str(), stages);
        x = b.conv(x, p + ".conv", 2);
        if (stages) keep(x, p.c_str(), stages);
    }

    // [T, F, C] -> features (c f) per frame: [F, C, T] -> [F*C, T].
    x = ggml_cont(ctx, ggml_permute(ctx, x, 2, 0, 1, 3));
    x = ggml_reshape_2d(ctx, x, x->ne[0] * x->ne[1], frames);
    x = b.linear(x, "frontend.linear.w", "frontend.linear.b");  // [128, T]
    keep(x, "frontend", stages);

    for (int l = 0; l < model->layers; ++l) {
        const std::string p = "layer" + std::to_string(l);
        x = ggml_add(ctx, x, b.attention(x, p + ".attn"));
        x = ggml_add(ctx, x, b.feed_forward(x, p + ".ff"));
    }
    x = b.rms(x, b.w("norm"));
    keep(x, "transformer", stages);
    ggml_tensor* logits = b.linear(x, "head.w", "head.b");  // [2, T]
    ggml_set_output(logits);

    ggml_cgraph* graph = ggml_new_graph_custom(ctx, kGraphSize, false);
    ggml_build_forward_expand(graph, logits);
    for (ggml_tensor* s : stage_list) ggml_build_forward_expand(graph, s);

    ggml_gallocr_t alloc = ggml_gallocr_new(ggml_backend_get_default_buffer_type(model->backend));
    std::unique_ptr<std::remove_pointer_t<ggml_gallocr_t>, decltype(&ggml_gallocr_free)> alloc_guard(alloc, ggml_gallocr_free);
    if (!ggml_gallocr_alloc_graph(alloc, graph)) { *error = "cannot allocate compute memory"; return false; }

    ggml_backend_tensor_set(input, spect, 0, ggml_nbytes(input));
    for (auto& [n, p] : b.positions) {
        std::vector<int32_t> values(n);
        for (int i = 0; i < n; ++i) values[i] = i;
        ggml_backend_tensor_set(p, values.data(), 0, ggml_nbytes(p));
    }
    ggml_backend_cpu_set_n_threads(model->backend, threads < 1 ? 1 : threads);
    if (ggml_backend_graph_compute(model->backend, graph) != GGML_STATUS_SUCCESS) {
        *error = "compute failed"; return false;
    }

    std::vector<float> both(2 * static_cast<size_t>(frames));
    ggml_backend_tensor_get(logits, both.data(), 0, ggml_nbytes(logits));
    out->beat.resize(frames);
    out->downbeat.resize(frames);
    for (int i = 0; i < frames; ++i) {
        // SumHead: beats are beat + downbeat evidence.
        out->downbeat[i] = both[2 * i + 1];
        out->beat[i] = both[2 * i] + both[2 * i + 1];
    }
    out->stages.clear();
    for (ggml_tensor* s : stage_list) {
        std::vector<float> values(ggml_nelements(s));
        ggml_backend_tensor_get(s, values.data(), 0, ggml_nbytes(s));
        out->stages.emplace_back(ggml_get_name(s), std::move(values));
    }
    return true;
}

// ---- Front end and whole-song pipeline -------------------------------------

namespace {

// In-place iterative radix-2 FFT (n a power of two).
void fft(std::vector<std::complex<double>>& a) {
    const size_t n = a.size();
    for (size_t i = 1, j = 0; i < n; ++i) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) std::swap(a[i], a[j]);
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        const double angle = -2.0 * kPi / static_cast<double>(len);
        const std::complex<double> wlen(std::cos(angle), std::sin(angle));
        for (size_t i = 0; i < n; i += len) {
            std::complex<double> w(1.0, 0.0);
            for (size_t k = 0; k < len / 2; ++k) {
                const std::complex<double> u = a[i + k], v = a[i + k + len / 2] * w;
                a[i + k] = u + v;
                a[i + k + len / 2] = u - v;
                w *= wlen;
            }
        }
    }
}

// Beat This! deduplicate_peaks(width=1): runs of adjacent frames become
// their running mean.
std::vector<double> deduplicate(const std::vector<int>& peaks) {
    std::vector<double> result;
    if (peaks.empty()) return result;
    double p = peaks[0];
    int count = 1;
    for (size_t i = 1; i < peaks.size(); ++i) {
        if (peaks[i] - p <= 1) {
            ++count;
            p += (peaks[i] - p) / count;
        } else {
            result.push_back(p);
            p = peaks[i];
            count = 1;
        }
    }
    result.push_back(p);
    return result;
}

// Frames whose logit is the maximum within +/-3 frames and above 0.
std::vector<int> peaks(const std::vector<float>& logits) {
    std::vector<int> out;
    const int n = static_cast<int>(logits.size());
    for (int i = 0; i < n; ++i) {
        if (!(logits[i] > 0.0f)) continue;
        bool is_max = true;
        for (int j = std::max(0, i - 3); j <= std::min(n - 1, i + 3) && is_max; ++j) {
            if (logits[j] > logits[i]) is_max = false;
        }
        if (is_max) out.push_back(i);
    }
    return out;
}

// Sub-frame peak times: a single-frame peak (an integer position) moves to
// the vertex of the parabola through its logit and its neighbours, by at
// most half a frame. Merged runs (half-integer positions) stay as they are.
void refine_peaks(const std::vector<float>& logits, std::vector<double>* positions) {
    const int n = static_cast<int>(logits.size());
    for (double& p : *positions) {
        const int i = static_cast<int>(p);
        if (i != p || i <= 0 || i >= n - 1) continue;
        const double a = logits[i - 1], b = logits[i], c = logits[i + 1];
        const double curvature = a - 2 * b + c;
        if (!(curvature < 0)) continue;
        const double shift = 0.5 * (a - c) / curvature;
        p += std::max(-0.5, std::min(0.5, shift));
    }
}

}  // namespace

bool spectrogram(const Model* model, const float* pcm, size_t samples,
                 std::vector<float>* spect, std::string* error) {
    if (!model || !pcm || !spect) { *error = "bad arguments"; return false; }
    const int half = kFftSize / 2;
    if (samples <= static_cast<size_t>(half)) { *error = "audio too short"; return false; }
    const size_t frames = 1 + samples / kHop;
    const int bins = half + 1;
    std::vector<double> window(kFftSize);
    for (int i = 0; i < kFftSize; ++i) window[i] = 0.5 - 0.5 * std::cos(2.0 * kPi * i / kFftSize);
    // Centre each frame on t * hop, reflecting the signal at both ends.
    auto sample = [&](long long i) -> double {
        const long long n = static_cast<long long>(samples);
        if (i < 0) i = -i;
        if (i >= n) i = 2 * (n - 1) - i;
        return pcm[i];
    };
    const double norm = 1.0 / std::sqrt(static_cast<double>(kFftSize));
    std::vector<std::complex<double>> buf(kFftSize);
    std::vector<double> mag(bins);
    spect->assign(frames * kMelBands, 0.0f);
    for (size_t f = 0; f < frames; ++f) {
        const long long start = static_cast<long long>(f) * kHop - half;
        for (int i = 0; i < kFftSize; ++i) buf[i] = {sample(start + i) * window[i], 0.0};
        fft(buf);
        for (int k = 0; k < bins; ++k) mag[k] = std::abs(buf[k]) * norm;
        float* row = spect->data() + f * kMelBands;
        for (int m = 0; m < kMelBands; ++m) {
            double sum = 0.0;
            for (int k = 0; k < bins; ++k) sum += mag[k] * model->mel_fb[static_cast<size_t>(k) * kMelBands + m];
            row[m] = static_cast<float>(std::log1p(1000.0 * sum));
        }
    }
    return true;
}

bool track(Model* model, const float* pcm, size_t samples, int threads,
           const std::atomic<bool>* cancel, Track* out, std::string* error,
           bool refine) {
    std::vector<float> spect;
    if (!spectrogram(model, pcm, samples, &spect, error)) return false;
    const int total = static_cast<int>(spect.size() / kMelBands);
    constexpr int border = 6;
    constexpr int step = kChunkFrames - 2 * border;
    // Beat This! split_piece: starts at -border every step; the last chunk
    // ends at the end of the song (avoid_short_end).
    std::vector<int> starts;
    for (int s = -border; s < total - border; s += step) starts.push_back(s);
    if (total > step) starts.back() = total - (kChunkFrames - border);

    std::vector<float> beat(total, -1000.0f), downbeat(total, -1000.0f);
    std::vector<float> chunk;
    // keep_first: later chunks first, so earlier ones overwrite the overlap.
    for (auto it = starts.rbegin(); it != starts.rend(); ++it) {
        if (cancel && cancel->load()) { *error = "cancelled"; return false; }
        const int start = *it;
        const int from = std::max(start, 0), to = std::min(start + kChunkFrames, total);
        const int left = std::max(0, -start);
        const int right = std::max(0, std::min(border, start + kChunkFrames - total));
        const int frames = left + (to - from) + right;
        chunk.assign(static_cast<size_t>(frames) * kMelBands, 0.0f);
        std::copy(spect.begin() + static_cast<size_t>(from) * kMelBands,
                  spect.begin() + static_cast<size_t>(to) * kMelBands,
                  chunk.begin() + static_cast<size_t>(left) * kMelBands);
        ChunkResult r;
        if (!predict_chunk(model, chunk.data(), frames, threads, false, &r, error)) return false;
        // Drop the borders: chunk frame i is song frame start + i.
        for (int i = border; i < frames - border; ++i) {
            const int f = start + i;
            if (f < 0 || f >= total) continue;
            beat[f] = r.beat[i];
            downbeat[f] = r.downbeat[i];
        }
    }

    std::vector<double> beats = deduplicate(peaks(beat));
    std::vector<double> downs = deduplicate(peaks(downbeat));
    if (refine) {
        refine_peaks(beat, &beats);
        refine_peaks(downbeat, &downs);
    }
    for (double& b : beats) b /= kFramesPerSecond;
    for (double& d : downs) {
        d /= kFramesPerSecond;
        if (beats.empty()) continue;
        double best = beats[0];
        for (double b : beats) if (std::abs(b - d) < std::abs(best - d)) best = b;
        d = best;
    }
    std::sort(downs.begin(), downs.end());
    downs.erase(std::unique(downs.begin(), downs.end()), downs.end());
    out->beats = std::move(beats);
    out->downbeats = std::move(downs);
    out->frames = total;
    return true;
}

}  // namespace sonus_beat

