// Sonus 1.7 AutoLyrics, AL3: JNI glue between WhisperNative.kt and
// sonus_asr.cpp. It only converts arguments and results; every decision
// (model integrity, decoding, cancellation policy) is made in Kotlin or in
// sonus_asr.cpp.
#include <jni.h>

#include <atomic>
#include <string>

#include "sonus_asr.h"

namespace {

std::string utf8_of(JNIEnv* env, jstring value) {
    if (value == nullptr) return {};
    const char* chars = env->GetStringUTFChars(value, nullptr);
    if (chars == nullptr) return {};
    std::string out(chars);
    env->ReleaseStringUTFChars(value, chars);
    return out;
}

// [status byte][UTF-8 payload]: the payload may hold any UTF-8 (lyrics can
// contain characters that JNI's modified UTF-8 strings cannot), so Kotlin
// decodes it itself.
jbyteArray result_bytes(JNIEnv* env, sonus_asr::Status status, const std::string& payload) {
    const jsize size = static_cast<jsize>(payload.size() + 1);
    jbyteArray out = env->NewByteArray(size);
    if (out == nullptr) return nullptr;
    const jbyte code = static_cast<jbyte>(status);
    env->SetByteArrayRegion(out, 0, 1, &code);
    env->SetByteArrayRegion(out, 1, size - 1, reinterpret_cast<const jbyte*>(payload.data()));
    return out;
}

}  // namespace

extern "C" {

JNIEXPORT jstring JNICALL
Java_com_sonus_sonus_1next_autolyrics_WhisperNative_nativeEngineLabel(JNIEnv* env, jobject) {
    return env->NewStringUTF(sonus_asr::engine_label());
}

JNIEXPORT jlong JNICALL
Java_com_sonus_sonus_1next_autolyrics_WhisperNative_nativeNewCancelFlag(JNIEnv*, jobject) {
    return reinterpret_cast<jlong>(new std::atomic<bool>(false));
}

JNIEXPORT void JNICALL
Java_com_sonus_sonus_1next_autolyrics_WhisperNative_nativeCancel(JNIEnv*, jobject, jlong flag) {
    if (flag != 0) reinterpret_cast<std::atomic<bool>*>(flag)->store(true);
}

JNIEXPORT void JNICALL
Java_com_sonus_sonus_1next_autolyrics_WhisperNative_nativeFreeCancelFlag(JNIEnv*, jobject, jlong flag) {
    delete reinterpret_cast<std::atomic<bool>*>(flag);
}

JNIEXPORT jbyteArray JNICALL
Java_com_sonus_sonus_1next_autolyrics_WhisperNative_nativeTranscribe(
        JNIEnv* env, jobject,
        jstring model_path, jobject pcm, jlong n_samples,
        jint threads, jstring language, jstring dtw_preset, jint beam_size,
        jlong cancel_flag) {
    const auto* samples = static_cast<const float*>(env->GetDirectBufferAddress(pcm));
    const jlong capacity = env->GetDirectBufferCapacity(pcm);
    if (samples == nullptr || capacity < 0 || n_samples > capacity) {
        return result_bytes(env, sonus_asr::Status::invalid_argument, "the PCM buffer is not a direct float buffer");
    }
    sonus_asr::Options options;
    options.threads = threads;
    options.language = utf8_of(env, language);
    options.dtw_preset = utf8_of(env, dtw_preset);
    options.beam_size = beam_size;
    const std::string path = utf8_of(env, model_path);
    const auto result = sonus_asr::transcribe(
        path.c_str(), samples, n_samples, options,
        reinterpret_cast<const std::atomic<bool>*>(cancel_flag));
    return result_bytes(env, result.status, result.payload);
}

}  // extern "C"
