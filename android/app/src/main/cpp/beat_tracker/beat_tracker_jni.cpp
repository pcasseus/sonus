// Sonus 1.7 Fusion: JNI glue between BeatTrackerNative.kt and
// beat_tracker.cpp. It only converts arguments and results.
#include <jni.h>

#include <atomic>
#include <string>
#include <vector>

#include "beat_tracker.h"

namespace {

// Result layout (doubles): [status, frames, beats, downbeats, beat times...,
// downbeat times...]. Status: 0 ok, 1 cancelled, 2 bad weights, 3 failed.
jdoubleArray result(JNIEnv* env, int status, const sonus_beat::Track* track) {
    std::vector<double> out = {static_cast<double>(status), 0, 0, 0};
    if (track) {
        out[1] = track->frames;
        out[2] = static_cast<double>(track->beats.size());
        out[3] = static_cast<double>(track->downbeats.size());
        out.insert(out.end(), track->beats.begin(), track->beats.end());
        out.insert(out.end(), track->downbeats.begin(), track->downbeats.end());
    }
    jdoubleArray array = env->NewDoubleArray(static_cast<jsize>(out.size()));
    if (array) env->SetDoubleArrayRegion(array, 0, static_cast<jsize>(out.size()), out.data());
    return array;
}

}  // namespace

extern "C" {

JNIEXPORT jlong JNICALL
Java_com_sonus_sonus_1next_beattracker_BeatTrackerNative_nativeNewCancelFlag(JNIEnv*, jobject) {
    return reinterpret_cast<jlong>(new std::atomic<bool>(false));
}

JNIEXPORT void JNICALL
Java_com_sonus_sonus_1next_beattracker_BeatTrackerNative_nativeCancel(JNIEnv*, jobject, jlong flag) {
    if (flag != 0) reinterpret_cast<std::atomic<bool>*>(flag)->store(true);
}

JNIEXPORT void JNICALL
Java_com_sonus_sonus_1next_beattracker_BeatTrackerNative_nativeFreeCancelFlag(JNIEnv*, jobject, jlong flag) {
    delete reinterpret_cast<std::atomic<bool>*>(flag);
}

JNIEXPORT jdoubleArray JNICALL
Java_com_sonus_sonus_1next_beattracker_BeatTrackerNative_nativeTrack(
    JNIEnv* env, jobject, jstring weights_path, jobject pcm, jlong samples, jint threads, jlong flag) {
    const auto* cancel = reinterpret_cast<const std::atomic<bool>*>(flag);
    const float* data = pcm ? static_cast<const float*>(env->GetDirectBufferAddress(pcm)) : nullptr;
    const jlong capacity = pcm ? env->GetDirectBufferCapacity(pcm) : -1;
    if (!data || weights_path == nullptr || samples <= 0 || capacity < samples) return result(env, 3, nullptr);
    const char* chars = env->GetStringUTFChars(weights_path, nullptr);
    if (!chars) return result(env, 3, nullptr);
    const std::string path(chars);
    env->ReleaseStringUTFChars(weights_path, chars);

    std::string error;
    sonus_beat::Model* model = sonus_beat::load(path, &error);
    if (!model) return result(env, 2, nullptr);
    sonus_beat::Track track;
    const bool ok = sonus_beat::track(model, data, static_cast<size_t>(samples), threads, cancel, &track, &error);
    sonus_beat::free_model(model);
    if (!ok) return result(env, error == "cancelled" ? 1 : 3, nullptr);
    return result(env, 0, &track);
}

}  // extern "C"
