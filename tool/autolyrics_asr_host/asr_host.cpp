// Sonus 1.7 AutoLyrics, AL3: host test harness for sonus_asr (see README.md).
//
//   asr_host escape
//   asr_host run <model> <wav16k> <out.json> [threads]
//   asr_host cancel <model> <wav16k> <after_ms> [threads]
//   asr_host precancel <model> <wav16k>
//   asr_host badmodel <path> <wav16k>
//
// The WAV must be 16 kHz, mono, 16-bit PCM. Exit code 0 means the check
// passed; anything else is a failure, explained on stderr.
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <string>
#include <thread>
#include <vector>

#include "sonus_asr.h"

namespace {

using Clock = std::chrono::steady_clock;

double seconds_since(Clock::time_point start) {
    return std::chrono::duration<double>(Clock::now() - start).count();
}

bool read_wav16k(const char* path, std::vector<float>* out) {
    std::ifstream file(path, std::ios::binary);
    if (!file) return false;
    std::vector<char> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    if (bytes.size() < 12 || std::memcmp(bytes.data(), "RIFF", 4) != 0 ||
        std::memcmp(bytes.data() + 8, "WAVE", 4) != 0) {
        return false;
    }
    auto u16 = [&](size_t at) { return static_cast<uint16_t>(static_cast<uint8_t>(bytes[at]) | (static_cast<uint8_t>(bytes[at + 1]) << 8)); };
    auto u32 = [&](size_t at) { return static_cast<uint32_t>(u16(at) | (static_cast<uint32_t>(u16(at + 2)) << 16)); };
    size_t at = 12;
    bool format_ok = false;
    while (at + 8 <= bytes.size()) {
        const uint32_t size = u32(at + 4);
        const size_t body = at + 8;
        if (std::memcmp(bytes.data() + at, "fmt ", 4) == 0) {
            format_ok = u16(body) == 1 && u16(body + 2) == 1 && u32(body + 4) == 16000 && u16(body + 14) == 16;
        } else if (std::memcmp(bytes.data() + at, "data", 4) == 0) {
            if (!format_ok) return false;
            const size_t count = std::min<size_t>(size, bytes.size() - body) / 2;
            out->resize(count);
            for (size_t i = 0; i < count; ++i) {
                (*out)[i] = static_cast<int16_t>(u16(body + 2 * i)) / 32768.0f;
            }
            return true;
        }
        at = body + size + (size & 1);
    }
    return false;
}

int fail(const std::string& message) {
    std::fprintf(stderr, "FAIL: %s\n", message.c_str());
    return 1;
}

const char* status_name(sonus_asr::Status status) {
    switch (status) {
        case sonus_asr::Status::ok: return "ok";
        case sonus_asr::Status::cancelled: return "cancelled";
        case sonus_asr::Status::model_error: return "model_error";
        case sonus_asr::Status::invalid_argument: return "invalid_argument";
        case sonus_asr::Status::engine_error: return "engine_error";
    }
    return "?";
}

int check_escape() {
    struct Case {
        std::string in;
        std::string out;
    };
    const Case cases[] = {
        {"plain", "plain"},
        {"a\"b\\c", "a\\\"b\\\\c"},
        {"line\nnext\ttab", "line\\nnext\\ttab"},
        {std::string("\x01", 1), "\\u0001"},
        {"caf\xC3\xA9", "caf\xC3\xA9"},                    // valid 2-byte
        {"\xF0\x9F\x8E\xB5", "\xF0\x9F\x8E\xB5"},          // valid 4-byte
        {"bad\xC3", "bad\xEF\xBF\xBD"},                    // truncated
        {"\xC0\xAF", "\xEF\xBF\xBD\xEF\xBF\xBD"},          // overlong
        {"\xED\xA0\x80", "\xEF\xBF\xBD\xEF\xBF\xBD\xEF\xBF\xBD"},  // surrogate
        {"\xFF", "\xEF\xBF\xBD"},
    };
    for (const auto& c : cases) {
        const std::string got = sonus_asr::json_escape(c.in);
        if (got != c.out) return fail("json_escape of case \"" + c.out + "\" gave \"" + got + "\"");
    }
    std::printf("escape: %zu cases passed\n", sizeof(cases) / sizeof(cases[0]));
    return 0;
}

}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) return fail("usage: see the header of asr_host.cpp");
    const std::string mode = argv[1];
    if (mode == "escape") return check_escape();
    if (argc < 4) return fail("missing arguments");

    std::vector<float> pcm;
    if (!read_wav16k(argv[3], &pcm)) return fail("not a 16 kHz mono 16-bit WAV");
    sonus_asr::Options options;

    if (mode == "run") {
        if (argc < 5) return fail("missing output path");
        if (argc > 5) options.threads = std::atoi(argv[5]);
        const auto start = Clock::now();
        const auto result = sonus_asr::transcribe(argv[2], pcm.data(), pcm.size(), options, nullptr);
        const double elapsed = seconds_since(start);
        if (result.status != sonus_asr::Status::ok) return fail(std::string("status ") + status_name(result.status) + ": " + result.payload);
        std::ofstream(argv[4], std::ios::binary) << result.payload;
        std::printf("run: ok, %.1f s audio in %.1f s (rtf %.3f), %zu bytes of JSON\n",
                    pcm.size() / 16000.0, elapsed, elapsed / (pcm.size() / 16000.0), result.payload.size());
        return 0;
    }

    if (mode == "cancel") {
        const int after_ms = std::atoi(argv[4]);
        if (argc > 5) options.threads = std::atoi(argv[5]);
        std::atomic<bool> cancel(false);
        Clock::time_point cancelled_at;
        std::thread stopper([&] {
            std::this_thread::sleep_for(std::chrono::milliseconds(after_ms));
            cancelled_at = Clock::now();
            cancel.store(true);
        });
        const auto start = Clock::now();
        const auto result = sonus_asr::transcribe(argv[2], pcm.data(), pcm.size(), options, &cancel);
        const auto returned = Clock::now();
        stopper.join();
        if (result.status != sonus_asr::Status::cancelled) return fail(std::string("expected cancelled, got ") + status_name(result.status));
        if (result.payload.find("segments") != std::string::npos) return fail("a cancelled run returned a transcript");
        const double latency = std::chrono::duration<double>(returned - cancelled_at).count();
        std::printf("cancel: cancelled after %d ms; returned %.3f s after the request (total %.1f s)\n",
                    after_ms, latency, std::chrono::duration<double>(returned - start).count());
        if (latency > 2.0) return fail("cancellation took longer than 2 s");
        return 0;
    }

    if (mode == "precancel") {
        std::atomic<bool> cancel(true);
        const auto start = Clock::now();
        const auto result = sonus_asr::transcribe(argv[2], pcm.data(), pcm.size(), options, &cancel);
        if (result.status != sonus_asr::Status::cancelled) return fail(std::string("expected cancelled, got ") + status_name(result.status));
        std::printf("precancel: cancelled in %.3f s without loading the model\n", seconds_since(start));
        return 0;
    }

    if (mode == "badmodel") {
        const auto result = sonus_asr::transcribe(argv[2], pcm.data(), pcm.size(), options, nullptr);
        if (result.status != sonus_asr::Status::model_error) return fail(std::string("expected model_error, got ") + status_name(result.status));
        std::printf("badmodel: model_error as expected\n");
        return 0;
    }
    return fail("unknown mode " + mode);
}
