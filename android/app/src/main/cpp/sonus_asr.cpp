#include "sonus_asr.h"

#include <cstdio>
#include <memory>
#include <vector>

#include "whisper.h"

namespace sonus_asr {
namespace {

// The vendored release (third_party/whisper.cpp/SONUS_VENDOR.md).
constexpr const char* kEngineLabel = "whisper.cpp v1.9.6";

struct ContextDeleter {
    void operator()(whisper_context* ctx) const { whisper_free(ctx); }
};

bool dtw_preset_of(const std::string& name, whisper_alignment_heads_preset* out) {
    struct Entry {
        const char* name;
        whisper_alignment_heads_preset preset;
    };
    static const Entry kPresets[] = {
        {"tiny.en", WHISPER_AHEADS_TINY_EN},
        {"tiny", WHISPER_AHEADS_TINY},
        {"base.en", WHISPER_AHEADS_BASE_EN},
        {"base", WHISPER_AHEADS_BASE},
        {"small.en", WHISPER_AHEADS_SMALL_EN},
        {"small", WHISPER_AHEADS_SMALL},
        {"medium.en", WHISPER_AHEADS_MEDIUM_EN},
        {"medium", WHISPER_AHEADS_MEDIUM},
        {"large.v3.turbo", WHISPER_AHEADS_LARGE_V3_TURBO},
    };
    for (const auto& entry : kPresets) {
        if (name == entry.name) {
            *out = entry.preset;
            return true;
        }
    }
    return false;
}

bool is_cancelled(const std::atomic<bool>* cancel) {
    return cancel != nullptr && cancel->load(std::memory_order_relaxed);
}

void silent_log(ggml_log_level, const char*, void*) {}

std::string number(double value) {
    char buffer[32];
    std::snprintf(buffer, sizeof(buffer), "%.4f", value);
    return buffer;
}

struct Word {
    std::string text;
    int64_t start_ms = 0;
    double probability_sum = 0;
    int tokens = 0;
};

// Groups one segment's tokens into words, as the AL0 scripts did
// (research/autolyrics-al0/scripts/hyp.py, from_whispercpp): special
// tokens are dropped; a token whose text starts with a space starts a new
// word; a word's time is its first token's DTW time, or the segment start
// when the token has none; its probability is the mean of its tokens'.
std::vector<Word> words_of(whisper_context* ctx, int segment, int64_t segment_start_ms) {
    std::vector<Word> words;
    const whisper_token eot = whisper_token_eot(ctx);
    const int n_tokens = whisper_full_n_tokens(ctx, segment);
    for (int i = 0; i < n_tokens; ++i) {
        const whisper_token_data data = whisper_full_get_token_data(ctx, segment, i);
        if (data.id >= eot) continue;  // [_BEG_], [_TT_n] and other specials
        const char* raw = whisper_full_get_token_text(ctx, segment, i);
        const std::string text = raw != nullptr ? raw : "";
        if (words.empty() || (!text.empty() && text[0] == ' ')) {
            Word word;
            word.start_ms = data.t_dtw >= 0 ? data.t_dtw * 10 : segment_start_ms;
            words.push_back(word);
        }
        Word& word = words.back();
        word.text += text;
        word.probability_sum += data.p;
        word.tokens += 1;
    }
    return words;
}

std::string transcript_json(whisper_context* ctx) {
    std::string out = "{\"engine\":\"";
    out += kEngineLabel;
    out += "\",\"segments\":[";
    const int n_segments = whisper_full_n_segments(ctx);
    for (int s = 0; s < n_segments; ++s) {
        const int64_t start_ms = whisper_full_get_segment_t0(ctx, s) * 10;
        const int64_t end_ms = whisper_full_get_segment_t1(ctx, s) * 10;
        const char* text = whisper_full_get_segment_text(ctx, s);
        if (s > 0) out += ',';
        out += "{\"startMs\":" + std::to_string(start_ms);
        out += ",\"endMs\":" + std::to_string(end_ms);
        out += ",\"noSpeech\":" + number(whisper_full_get_segment_no_speech_prob(ctx, s));
        out += ",\"text\":\"" + json_escape(text != nullptr ? text : "") + "\"";
        out += ",\"words\":[";
        const auto words = words_of(ctx, s, start_ms);
        for (size_t w = 0; w < words.size(); ++w) {
            const Word& word = words[w];
            if (w > 0) out += ',';
            out += "{\"text\":\"" + json_escape(word.text) + "\"";
            out += ",\"startMs\":" + std::to_string(word.start_ms);
            out += ",\"p\":" + number(word.tokens > 0 ? word.probability_sum / word.tokens : 0.0);
            out += '}';
        }
        out += "]}";
    }
    out += "]}";
    return out;
}

// The length of the valid UTF-8 sequence starting at [i], or 0.
size_t utf8_sequence_length(const std::string& text, size_t i) {
    const auto byte = [&](size_t k) { return static_cast<unsigned char>(text[k]); };
    const unsigned char lead = byte(i);
    size_t length;
    unsigned int min_code;
    if (lead < 0x80) return 1;
    if ((lead & 0xE0) == 0xC0) {
        length = 2;
        min_code = 0x80;
    } else if ((lead & 0xF0) == 0xE0) {
        length = 3;
        min_code = 0x800;
    } else if ((lead & 0xF8) == 0xF0) {
        length = 4;
        min_code = 0x10000;
    } else {
        return 0;
    }
    if (i + length > text.size()) return 0;
    unsigned int code = lead & (0x7F >> length);
    for (size_t k = 1; k < length; ++k) {
        if ((byte(i + k) & 0xC0) != 0x80) return 0;
        code = (code << 6) | (byte(i + k) & 0x3F);
    }
    if (code < min_code || code > 0x10FFFF || (code >= 0xD800 && code <= 0xDFFF)) return 0;
    return length;
}

}  // namespace

const char* engine_label() { return kEngineLabel; }

std::string json_escape(const std::string& text) {
    std::string out;
    out.reserve(text.size() + 8);
    size_t i = 0;
    while (i < text.size()) {
        const size_t length = utf8_sequence_length(text, i);
        if (length == 0) {
            out += "\xEF\xBF\xBD";  // U+FFFD
            i += 1;
            continue;
        }
        if (length == 1) {
            const char c = text[i];
            switch (c) {
                case '"': out += "\\\""; break;
                case '\\': out += "\\\\"; break;
                case '\n': out += "\\n"; break;
                case '\r': out += "\\r"; break;
                case '\t': out += "\\t"; break;
                default:
                    if (static_cast<unsigned char>(c) < 0x20) {
                        char buffer[8];
                        std::snprintf(buffer, sizeof(buffer), "\\u%04x", c);
                        out += buffer;
                    } else {
                        out += c;
                    }
            }
        } else {
            out.append(text, i, length);
        }
        i += length;
    }
    return out;
}

Result transcribe(const char* model_path,
                  const float* samples,
                  int64_t n_samples,
                  const Options& options,
                  const std::atomic<bool>* cancel) {
    if (model_path == nullptr || samples == nullptr || n_samples <= 0 ||
        n_samples > INT32_MAX || options.threads <= 0 || options.beam_size <= 0) {
        return {Status::invalid_argument, "invalid arguments"};
    }
    if (is_cancelled(cancel)) return {Status::cancelled, "cancelled"};

    whisper_log_set(silent_log, nullptr);
    whisper_context_params cparams = whisper_context_default_params();
    cparams.use_gpu = false;
    // DTW token timing needs flash attention off (AL0, whisper-cli -nfa).
    cparams.flash_attn = false;
    if (!options.dtw_preset.empty()) {
        whisper_alignment_heads_preset preset;
        if (!dtw_preset_of(options.dtw_preset, &preset)) {
            return {Status::invalid_argument, "unknown DTW preset"};
        }
        cparams.dtw_token_timestamps = true;
        cparams.dtw_aheads_preset = preset;
    }

    std::unique_ptr<whisper_context, ContextDeleter> ctx(
        whisper_init_from_file_with_params(model_path, cparams));
    if (!ctx) return {Status::model_error, "the model could not be loaded"};
    if (is_cancelled(cancel)) return {Status::cancelled, "cancelled"};

    // whisper-cli's settings for `-l en -ojf` (examples/cli/cli.cpp).
    whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH);
    params.n_threads = options.threads;
    params.language = options.language.c_str();
    params.translate = false;
    params.detect_language = false;
    params.print_realtime = false;
    params.print_progress = false;
    params.print_timestamps = false;
    params.print_special = false;
    params.token_timestamps = true;
    params.thold_pt = 0.01f;
    params.max_len = 0;
    params.beam_search.beam_size = options.beam_size;
    params.temperature = 0.0f;
    params.temperature_inc = 0.2f;
    params.entropy_thold = 2.40f;
    params.logprob_thold = -1.00f;
    params.no_speech_thold = 0.6f;
    params.abort_callback = [](void* data) {
        return is_cancelled(static_cast<const std::atomic<bool>*>(data));
    };
    params.abort_callback_user_data = const_cast<std::atomic<bool>*>(cancel);
    params.encoder_begin_callback = [](whisper_context*, whisper_state*, void* data) {
        return !is_cancelled(static_cast<const std::atomic<bool>*>(data));
    };
    params.encoder_begin_callback_user_data = const_cast<std::atomic<bool>*>(cancel);

    const int code = whisper_full(ctx.get(), params, samples, static_cast<int>(n_samples));
    // Checked first: an aborted run may report success with a partial
    // transcript, and a partial transcript is never returned.
    if (is_cancelled(cancel)) return {Status::cancelled, "cancelled"};
    if (code != 0) return {Status::engine_error, "the engine failed (" + std::to_string(code) + ")"};
    return {Status::ok, transcript_json(ctx.get())};
}

}  // namespace sonus_asr
