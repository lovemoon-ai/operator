// Native -> JVM bridge for the PICO native RGB pipeline's second output.
//
// libpico_openxr (NativeRecordingPipeline) encodes XR_PICO_camera_image frames
// with NDK MediaCodec on its own camera thread. The local SpatialMP4 recorder
// takes those packets natively (spatialmp4_write_rgb_native). Every other
// sink of the capture session -- live push, today -- is a Kotlin
// SpatialDataSink, so this library exposes the same kind of small C ABI and
// forwards each call to com.spatialmp4.picocapture.NativeRgbBridge, which
// hands the packet to those JVM sinks.
//
// libpico_openxr resolves the C ABI below with dlopen/dlsym. The library is
// loaded by the JVM first (System.loadLibrary from NativeRgbBridge), so
// JNI_OnLoad has cached the JavaVM before any native caller can reach it; a
// caller that finds no VM or an inactive bridge simply has no second output.
//
// Threading: the C ABI is called from the native camera thread. That thread
// is attached to the VM on first use and detached by a pthread key
// destructor when it exits, so the pipeline never manages JNI state itself.

#include <android/log.h>
#include <jni.h>
#include <pthread.h>

#include <atomic>
#include <cstddef>
#include <cstdint>

namespace {

constexpr const char *kTag = "Operator-PicoRgbBridge";
constexpr const char *kBridgeClass = "com/spatialmp4/picocapture/NativeRgbBridge";
constexpr int kAvPacketFlagKey = 0x0001;

JavaVM *g_vm = nullptr;
jclass g_bridge_class = nullptr;
jmethodID g_on_csd = nullptr;
jmethodID g_on_packet = nullptr;
std::atomic<bool> g_active{ false };
pthread_key_t g_detach_key;
bool g_detach_key_ready = false;

void detach_thread(void *) {
	if (g_vm) {
		g_vm->DetachCurrentThread();
	}
}

// Returns a JNIEnv for the calling thread, attaching it on first use.
JNIEnv *thread_env() {
	if (!g_vm) {
		return nullptr;
	}
	JNIEnv *env = nullptr;
	const jint status = g_vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6);
	if (status == JNI_OK) {
		return env;
	}
	if (status != JNI_EDETACHED) {
		return nullptr;
	}
	JavaVMAttachArgs args{ JNI_VERSION_1_6, "PicoNativeRgb", nullptr };
	if (g_vm->AttachCurrentThread(&env, &args) != JNI_OK) {
		__android_log_print(ANDROID_LOG_ERROR, kTag, "AttachCurrentThread failed");
		return nullptr;
	}
	if (g_detach_key_ready) {
		pthread_setspecific(g_detach_key, env);
	}
	return env;
}

bool clear_exception(JNIEnv *env, const char *what) {
	if (!env->ExceptionCheck()) {
		return false;
	}
	__android_log_print(ANDROID_LOG_ERROR, kTag, "NativeRgbBridge.%s threw", what);
	env->ExceptionDescribe();
	env->ExceptionClear();
	return true;
}

} // namespace

extern "C" JNIEXPORT jint JNICALL JNI_OnLoad(JavaVM *vm, void *) {
	JNIEnv *env = nullptr;
	if (vm->GetEnv(reinterpret_cast<void **>(&env), JNI_VERSION_1_6) != JNI_OK) {
		return JNI_ERR;
	}
	jclass local = env->FindClass(kBridgeClass);
	if (!local) {
		env->ExceptionClear();
		__android_log_print(ANDROID_LOG_ERROR, kTag, "%s not found", kBridgeClass);
		return JNI_ERR;
	}
	g_bridge_class = static_cast<jclass>(env->NewGlobalRef(local));
	env->DeleteLocalRef(local);
	g_on_csd = env->GetStaticMethodID(g_bridge_class, "onNativeRgbCsd", "(Ljava/lang/String;[BIII)Z");
	g_on_packet = env->GetStaticMethodID(g_bridge_class, "onNativeRgbPacket", "(Ljava/nio/ByteBuffer;JJZ)Z");
	if (!g_on_csd || !g_on_packet) {
		env->ExceptionClear();
		__android_log_print(ANDROID_LOG_ERROR, kTag, "NativeRgbBridge callbacks not found");
		return JNI_ERR;
	}
	g_detach_key_ready = pthread_key_create(&g_detach_key, detach_thread) == 0;
	g_vm = vm;
	return JNI_VERSION_1_6;
}

extern "C" JNIEXPORT void JNICALL
Java_com_spatialmp4_picocapture_NativeRgbBridge_nativeSetActive(JNIEnv *, jclass, jboolean active) {
	g_active.store(active == JNI_TRUE, std::memory_order_release);
}

// True while a capture session has JVM sinks that want the native RGB stream.
extern "C" __attribute__((visibility("default"))) bool
pico_rgb_bridge_active() {
	return g_vm != nullptr && g_active.load(std::memory_order_acquire);
}

// Codec configuration (Annex-B VPS/SPS/PPS or SPS/PPS) plus the geometry and
// delivered rate of the encoded stream. Returns false when no JVM sink took it.
extern "C" __attribute__((visibility("default"))) bool
pico_rgb_bridge_configure_rgb(const char *codec, const uint8_t *csd, size_t csd_size,
		int width, int height, int fps) {
	if (!pico_rgb_bridge_active() || !codec || !csd || csd_size == 0) {
		return false;
	}
	JNIEnv *env = thread_env();
	if (!env) {
		return false;
	}
	jstring codec_string = env->NewStringUTF(codec);
	jbyteArray bytes = env->NewByteArray(static_cast<jsize>(csd_size));
	if (!codec_string || !bytes) {
		clear_exception(env, "onNativeRgbCsd");
		if (codec_string) env->DeleteLocalRef(codec_string);
		if (bytes) env->DeleteLocalRef(bytes);
		return false;
	}
	env->SetByteArrayRegion(bytes, 0, static_cast<jsize>(csd_size), reinterpret_cast<const jbyte *>(csd));
	const jboolean ok = env->CallStaticBooleanMethod(g_bridge_class, g_on_csd, codec_string, bytes, width, height, fps);
	const bool threw = clear_exception(env, "onNativeRgbCsd");
	env->DeleteLocalRef(codec_string);
	env->DeleteLocalRef(bytes);
	return !threw && ok == JNI_TRUE;
}

// One encoded access unit. `data` is only valid for the duration of the call;
// the JVM sinks copy out of the direct buffer before returning.
extern "C" __attribute__((visibility("default"))) bool
pico_rgb_bridge_write_rgb(const uint8_t *data, size_t size, int64_t pts_us, int64_t duration_us, int flags) {
	if (!pico_rgb_bridge_active() || !data || size == 0) {
		return false;
	}
	JNIEnv *env = thread_env();
	if (!env) {
		return false;
	}
	jobject buffer = env->NewDirectByteBuffer(const_cast<uint8_t *>(data), static_cast<jlong>(size));
	if (!buffer) {
		clear_exception(env, "onNativeRgbPacket");
		return false;
	}
	const jboolean ok = env->CallStaticBooleanMethod(g_bridge_class, g_on_packet, buffer,
			static_cast<jlong>(pts_us) * 1000LL, static_cast<jlong>(duration_us) * 1000LL,
			(flags & kAvPacketFlagKey) ? JNI_TRUE : JNI_FALSE);
	const bool threw = clear_exception(env, "onNativeRgbPacket");
	env->DeleteLocalRef(buffer);
	return !threw && ok == JNI_TRUE;
}
