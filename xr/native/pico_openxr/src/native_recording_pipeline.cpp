#include "native_recording_pipeline.h"

#include <android/log.h>
#include <android/native_window.h>
#include <dlfcn.h>
#include <pthread.h>
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaFormat.h>

#define EGL_EGLEXT_PROTOTYPES 1
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>

#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <ctime>
#include <cstring>
#include <deque>
#include <string>
#include <thread>
#include <vector>

namespace {

constexpr const char *kTag = "Operator-NativeCapture";
constexpr int kColorFormatSurface = 0x7F000789;
constexpr int kAvPacketFlagKey = 0x0001;
// The NDK header in r26c omits the Java MediaCodec key-frame alias.  Bit 0 is
// the stable sync/key-frame flag used by MediaCodec.BufferInfo.
constexpr uint32_t kMediaCodecBufferFlagKeyFrame = 0x0001;
constexpr int kTrackHeadPose = 0;
constexpr int kTrackLeftHandJoints = 3;
constexpr int kTrackRightHandJoints = 4;
constexpr int kTrackRgbFrameIndexLeft = 9;
constexpr int kTrackRgbFrameIndexRight = 10;
constexpr int64_t kPoseSampleDurationUs = 11'111;
constexpr int64_t kHandSampleDurationUs = 16'667;
constexpr uint32_t kHjntMagic = 0x544E4A48; // "HJNT" little-endian.
constexpr uint16_t kHjntVersion = 1;
constexpr int kHjntHeaderBytes = 8;
constexpr int kHjntJointRecordBytes = 36;
constexpr int kHjntPayloadBytes = kHjntHeaderBytes + XR_HAND_JOINT_COUNT_EXT * kHjntJointRecordBytes;
constexpr int64_t kMaxStereoDeltaNs = 20'000'000;
constexpr auto kStartupTimeout = std::chrono::seconds(5);
constexpr auto kRuntimeCameraIdleTimeout = std::chrono::seconds(2);
constexpr auto kRuntimeEncoderIdleTimeout = std::chrono::seconds(2);

#define NC_LOGI(...) __android_log_print(ANDROID_LOG_INFO, kTag, __VA_ARGS__)
#define NC_LOGW(...) __android_log_print(ANDROID_LOG_WARN, kTag, __VA_ARGS__)
#define NC_LOGE(...) __android_log_print(ANDROID_LOG_ERROR, kTag, __VA_ARGS__)

using ActiveWriterFn = bool (*)();
using ConfigureRgbFn = bool (*)(const char *, const uint8_t *, size_t);
using WriteRgbFn = bool (*)(const uint8_t *, size_t, int64_t, int64_t, int);
using WriteMetadataFn = bool (*)(int, const uint8_t *, size_t, int64_t, int64_t);
using LiveActiveFn = bool (*)();
using LiveConfigureRgbFn = bool (*)(const char *, const uint8_t *, size_t, int, int, int);
using LiveWriteRgbFn = bool (*)(const uint8_t *, size_t, int64_t, int64_t, int);

struct EncodedPacketEvent {
	int64_t pts_us = 0;
};

class NativeMuxerApi {
public:
	~NativeMuxerApi() {
		if (library_) {
			dlclose(library_);
		}
	}

	bool resolve() {
		if (library_) {
			return available_ && configure_rgb_ && write_rgb_ && write_metadata_;
		}
		library_ = dlopen("libspatialmp4_writer.so", RTLD_NOW | RTLD_LOCAL);
		if (!library_) {
			NC_LOGE("dlopen libspatialmp4_writer.so failed: %s", dlerror());
			return false;
		}
		available_ = reinterpret_cast<ActiveWriterFn>(dlsym(library_, "spatialmp4_active_writer_available"));
		configure_rgb_ = reinterpret_cast<ConfigureRgbFn>(dlsym(library_, "spatialmp4_configure_rgb_native"));
		write_rgb_ = reinterpret_cast<WriteRgbFn>(dlsym(library_, "spatialmp4_write_rgb_native"));
		write_metadata_ = reinterpret_cast<WriteMetadataFn>(dlsym(library_, "spatialmp4_write_timed_metadata_native"));
		return available_ && configure_rgb_ && write_rgb_ && write_metadata_;
	}

	bool active() const { return available_ && available_(); }
	bool configure_rgb(const char *codec, const uint8_t *data, size_t size) const {
		return configure_rgb_ && configure_rgb_(codec, data, size);
	}
	bool write_rgb(const uint8_t *data, size_t size, int64_t pts_us, int64_t duration_us, int flags) const {
		return write_rgb_ && write_rgb_(data, size, pts_us, duration_us, flags);
	}
	bool write_metadata(int track, const uint8_t *data, size_t size, int64_t pts_us, int64_t duration_us) const {
		return write_metadata_ && write_metadata_(track, data, size, pts_us, duration_us);
	}

private:
	void *library_ = nullptr;
	ActiveWriterFn available_ = nullptr;
	ConfigureRgbFn configure_rgb_ = nullptr;
	WriteRgbFn write_rgb_ = nullptr;
	WriteMetadataFn write_metadata_ = nullptr;
};

// The JVM output: libpico_rgb_bridge forwards packets to the capture
// session's Kotlin SpatialDataSinks other than the SpatialMP4 muxer (which
// takes them natively above), i.e. live push.
class NativeLivePushApi {
public:
	~NativeLivePushApi() {
		if (library_) {
			dlclose(library_);
		}
	}

	bool resolve() {
		if (library_) {
			return active_ && configure_rgb_ && write_rgb_;
		}
		library_ = dlopen("libpico_rgb_bridge.so", RTLD_NOW | RTLD_LOCAL);
		if (!library_) {
			NC_LOGW("dlopen libpico_rgb_bridge.so failed: %s", dlerror());
			return false;
		}
		active_ = reinterpret_cast<LiveActiveFn>(dlsym(library_, "pico_rgb_bridge_active"));
		configure_rgb_ = reinterpret_cast<LiveConfigureRgbFn>(dlsym(library_, "pico_rgb_bridge_configure_rgb"));
		write_rgb_ = reinterpret_cast<LiveWriteRgbFn>(dlsym(library_, "pico_rgb_bridge_write_rgb"));
		return active_ && configure_rgb_ && write_rgb_;
	}

	bool active() const { return active_ && active_(); }
	bool configure_rgb(const char *codec, const uint8_t *data, size_t size, int width, int height, int fps) const {
		return configure_rgb_ && configure_rgb_(codec, data, size, width, height, fps);
	}
	bool write_rgb(const uint8_t *data, size_t size, int64_t pts_us, int64_t duration_us, int flags) const {
		return write_rgb_ && write_rgb_(data, size, pts_us, duration_us, flags);
	}

private:
	void *library_ = nullptr;
	LiveActiveFn active_ = nullptr;
	LiveConfigureRgbFn configure_rgb_ = nullptr;
	LiveWriteRgbFn write_rgb_ = nullptr;
};

// Where encoded RGB goes. Either pointer may be null; at least one is set.
struct RgbOutputs {
	NativeMuxerApi *recorder = nullptr;
	NativeLivePushApi *live = nullptr;
};

// Native port of capture_common's RgbRateGate: delivers at most one frame per
// target interval out of the faster camera rate, on a fixed grid so a target
// that does not divide the camera rate still averages to it. A frame up to
// 1/8 interval early counts as due so capture jitter does not drop frames
// when the target equals the camera rate.
class RateGate {
public:
	void set_target_fps(int fps) {
		interval_ns_ = 1'000'000'000LL / std::max(fps, 1);
		next_due_ns_ = kUnset;
	}

	int64_t interval_us() const { return interval_ns_ / 1'000; }

	// Earliest timestamp accept() could let through, widened by `slack` so
	// the two eyes of a stereo pair (captured up to `slack` apart) are both
	// uploaded. INT64_MIN when the next frame is due regardless.
	int64_t earliest_accepted_ns(int64_t slack_ns) const {
		if (next_due_ns_ == kUnset) return kUnset;
		return next_due_ns_ - interval_ns_ / 8 - slack_ns;
	}

	bool accept(int64_t timestamp_ns) {
		if (next_due_ns_ != kUnset && timestamp_ns < next_due_ns_ - interval_ns_ / 8) {
			return false;
		}
		// Advance on the grid; resync after a gap longer than one interval.
		next_due_ns_ = (next_due_ns_ == kUnset || timestamp_ns - next_due_ns_ > interval_ns_)
				? timestamp_ns + interval_ns_
				: next_due_ns_ + interval_ns_;
		return true;
	}

private:
	static constexpr int64_t kUnset = INT64_MIN;
	int64_t interval_ns_ = 33'333'333;
	int64_t next_due_ns_ = kUnset;
};

GLuint compile_shader(GLenum type, const char *source) {
	const GLuint shader = glCreateShader(type);
	glShaderSource(shader, 1, &source, nullptr);
	glCompileShader(shader);
	GLint ok = GL_FALSE;
	glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
	if (ok != GL_TRUE) {
		char log[1024]{};
		glGetShaderInfoLog(shader, sizeof(log), nullptr, log);
		NC_LOGE("shader compile failed: %s", log);
		glDeleteShader(shader);
		return 0;
	}
	return shader;
}

GLuint create_program() {
	static constexpr const char *vertex_source = R"(
attribute vec2 aPosition;
attribute vec2 aTexCoord;
varying vec2 vTexCoord;
void main() {
    gl_Position = vec4(aPosition, 0.0, 1.0);
    vTexCoord = aTexCoord;
})";
	static constexpr const char *fragment_source = R"(
precision mediump float;
uniform sampler2D uTexture;
varying vec2 vTexCoord;
void main() {
    gl_FragColor = texture2D(uTexture, vTexCoord);
})";
	const GLuint vs = compile_shader(GL_VERTEX_SHADER, vertex_source);
	const GLuint fs = compile_shader(GL_FRAGMENT_SHADER, fragment_source);
	if (!vs || !fs) {
		if (vs) glDeleteShader(vs);
		if (fs) glDeleteShader(fs);
		return 0;
	}
	const GLuint program = glCreateProgram();
	glAttachShader(program, vs);
	glAttachShader(program, fs);
	glBindAttribLocation(program, 0, "aPosition");
	glBindAttribLocation(program, 1, "aTexCoord");
	glLinkProgram(program);
	glDeleteShader(vs);
	glDeleteShader(fs);
	GLint ok = GL_FALSE;
	glGetProgramiv(program, GL_LINK_STATUS, &ok);
	if (ok != GL_TRUE) {
		char log[1024]{};
		glGetProgramInfoLog(program, sizeof(log), nullptr, log);
		NC_LOGE("program link failed: %s", log);
		glDeleteProgram(program);
		return 0;
	}
	return program;
}

class NativeSurfaceEncoder {
public:
	~NativeSurfaceEncoder() { release(); }

	// `fps` is the delivered-rate ceiling the encoder's rate control is
	// configured for; `bitrate` the codec bitrate at that rate.
	bool start(int width, int height, int eye_width, int fps, int bitrate, const std::string &codec_name,
			const RgbOutputs &outputs) {
		failed_ = false;
		last_error_.clear();
		width_ = width;
		height_ = height;
		eye_width_ = eye_width;
		fps_ = std::max(fps, 1);
		packet_duration_us_ = 1'000'000LL / fps_;
		codec_name_ = codec_name == "h264" ? "h264" : "hevc";
		outputs_ = outputs;
		const char *mime = codec_name_ == "h264" ? "video/avc" : "video/hevc";
		codec_ = AMediaCodec_createEncoderByType(mime);
		if (!codec_) {
			NC_LOGE("no NDK MediaCodec encoder for %s", mime);
			return false;
		}
		AMediaFormat *format = AMediaFormat_new();
		AMediaFormat_setString(format, AMEDIAFORMAT_KEY_MIME, mime);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_WIDTH, width_);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_HEIGHT, height_);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_FORMAT, kColorFormatSurface);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BIT_RATE, std::max(bitrate, 1'000'000));
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_FRAME_RATE, fps_);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_I_FRAME_INTERVAL, 1);
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_BITRATE_MODE, 1); // VBR.
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_STANDARD, 1); // BT.709.
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_TRANSFER, 3); // SDR video.
		AMediaFormat_setInt32(format, AMEDIAFORMAT_KEY_COLOR_RANGE, 2); // Limited.
		const media_status_t configured = AMediaCodec_configure(
				codec_, format, nullptr, nullptr, AMEDIACODEC_CONFIGURE_FLAG_ENCODE);
		AMediaFormat_delete(format);
		if (configured != AMEDIA_OK || AMediaCodec_createInputSurface(codec_, &window_) != AMEDIA_OK || !window_) {
			NC_LOGE("NDK MediaCodec configure/input Surface failed status=%d", configured);
			return false;
		}
		if (!setup_egl() || !setup_gl()) {
			return false;
		}
		if (AMediaCodec_start(codec_) != AMEDIA_OK) {
			NC_LOGE("AMediaCodec_start failed");
			return false;
		}
		codec_started_ = true;
		NC_LOGI("native %s Surface encoder started %dx%d@%d bitrate=%d",
				codec_name_.c_str(), width_, height_, fps_, bitrate);
		return true;
	}

	GLuint texture(int eye) const { return textures_[eye == 0 ? 0 : 1]; }

	void set_packet_duration_us(int64_t duration_us) { packet_duration_us_ = std::max<int64_t>(duration_us, 1); }

	// Live MediaCodec parameters; a refusal keeps the previous value.
	void set_bitrate(int bitrate) {
		set_parameter("video-bitrate", bitrate, "bitrate");
	}

	void request_sync_frame() {
		set_parameter("request-sync", 0, "keyframe request");
	}

	int64_t live_packets() const { return live_packets_; }
	int64_t live_rejected() const { return live_rejected_; }

	bool present(bool stereo, int64_t pts_ns) {
		if (!codec_started_ || display_ == EGL_NO_DISPLAY || surface_ == EGL_NO_SURFACE) return false;
		drain(false);
		if (failed_) return false;
		glViewport(0, 0, width_, height_);
		glClearColor(0.f, 0.f, 0.f, 1.f);
		glClear(GL_COLOR_BUFFER_BIT);
		draw_texture(textures_[0], 0, 0, stereo ? width_ / 2 : width_, height_);
		if (stereo) draw_texture(textures_[1], width_ / 2, 0, width_ / 2, height_);
		// Qualcomm's Surface encoder does not reliably preserve very large
		// absolute monotonic timestamps.  Present a session-relative timestamp
		// to EGL, then restore the absolute clock when draining MediaCodec.
		if (source_origin_ns_ < 0) source_origin_ns_ = pts_ns;
		int64_t relative_pts_ns = std::max<int64_t>(0, pts_ns - source_origin_ns_);
		if (relative_pts_ns <= last_relative_pts_ns_) relative_pts_ns = last_relative_pts_ns_ + 1'000;
		last_relative_pts_ns_ = relative_pts_ns;
		eglPresentationTimeANDROID(display_, surface_, relative_pts_ns);
		if (eglSwapBuffers(display_, surface_) != EGL_TRUE) {
			NC_LOGE("eglSwapBuffers failed 0x%x", eglGetError());
			return false;
		}
		drain(false);
		return !failed_;
	}

	bool poll() {
		drain(false);
		return !failed_;
	}

	bool finish() {
		if (!codec_started_) return !failed_;
		drain(false);
		if (failed_) return false;
		if (AMediaCodec_signalEndOfInputStream(codec_) != AMEDIA_OK) {
			failed_ = true;
			last_error_ = "AMediaCodec failed to signal end of input stream";
			return false;
		}
		for (int tries = 0; tries < 100 && !saw_eos_; ++tries) drain(true);
		if (!failed_ && !saw_eos_) {
			failed_ = true;
			last_error_ = "timed out draining the native RGB encoder";
		}
		return !failed_;
	}

	int64_t packets_written() const { return packets_written_; }
	const std::string &last_error() const { return last_error_; }
	bool pop_encoded_packet(EncodedPacketEvent &out) {
		if (encoded_packets_.empty()) return false;
		out = encoded_packets_.front();
		encoded_packets_.pop_front();
		return true;
	}

private:
	bool setup_egl() {
		display_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
		if (display_ == EGL_NO_DISPLAY || eglInitialize(display_, nullptr, nullptr) != EGL_TRUE) {
			NC_LOGE("eglInitialize failed 0x%x", eglGetError());
			return false;
		}
		const EGLint attrs[] = {
			EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
			EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT_KHR,
			EGL_SURFACE_TYPE, EGL_WINDOW_BIT, EGL_NONE
		};
		EGLint count = 0;
		if (eglChooseConfig(display_, attrs, &egl_config_, 1, &count) != EGL_TRUE || count < 1) {
			NC_LOGE("eglChooseConfig failed 0x%x", eglGetError());
			return false;
		}
		const EGLint context_attrs[] = { EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE };
		context_ = eglCreateContext(display_, egl_config_, EGL_NO_CONTEXT, context_attrs);
		surface_ = eglCreateWindowSurface(display_, egl_config_, window_, nullptr);
		if (context_ == EGL_NO_CONTEXT || surface_ == EGL_NO_SURFACE ||
				eglMakeCurrent(display_, surface_, surface_, context_) != EGL_TRUE) {
			NC_LOGE("EGL context/surface creation failed 0x%x", eglGetError());
			return false;
		}
		return true;
	}

	bool setup_gl() {
		program_ = create_program();
		if (!program_) return false;
		sampler_ = glGetUniformLocation(program_, "uTexture");
		glGenTextures(2, textures_.data());
		for (GLuint texture : textures_) {
			glBindTexture(GL_TEXTURE_2D, texture);
			glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
			glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
			glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
			glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
			glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, eye_width_, height_, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
		}
		glBindTexture(GL_TEXTURE_2D, 0);
		return glGetError() == GL_NO_ERROR;
	}

	void draw_texture(GLuint texture, int x, int y, int width, int height) {
		static constexpr GLfloat vertices[] = { -1.f, -1.f, 1.f, -1.f, -1.f, 1.f, 1.f, 1.f };
		// Vertical flip matches the previous Kotlin GLES encoder and camera metadata.
		static constexpr GLfloat texcoords[] = { 0.f, 1.f, 1.f, 1.f, 0.f, 0.f, 1.f, 0.f };
		glViewport(x, y, width, height);
		glUseProgram(program_);
		glActiveTexture(GL_TEXTURE0);
		glBindTexture(GL_TEXTURE_2D, texture);
		glUniform1i(sampler_, 0);
		glEnableVertexAttribArray(0);
		glEnableVertexAttribArray(1);
		glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, vertices);
		glVertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, 0, texcoords);
		glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
		glDisableVertexAttribArray(0);
		glDisableVertexAttribArray(1);
	}

	void set_parameter(const char *key, int value, const char *what) {
		if (!codec_started_ || !codec_) return;
		AMediaFormat *params = AMediaFormat_new();
		AMediaFormat_setInt32(params, key, value);
		const media_status_t status = AMediaCodec_setParameters(codec_, params);
		AMediaFormat_delete(params);
		if (status != AMEDIA_OK) {
			NC_LOGW("could not apply native %s %s live (status=%d)", codec_name_.c_str(), what, status);
		}
	}

	void configure_with_csd(const uint8_t *data, size_t size, const char *source) {
		if (rgb_configured_ || failed_ || !data || size == 0) return;
		if (outputs_.recorder && !outputs_.recorder->configure_rgb(codec_name_.c_str(), data, size)) {
			failed_ = true;
			last_error_ = "native muxer rejected " + codec_name_ + " codec configuration from " + source;
			NC_LOGE("native muxer rejected %s CSD from %s (%zu bytes)", codec_name_.c_str(), source, size);
			return;
		}
		if (outputs_.live && !outputs_.live->configure_rgb(codec_name_.c_str(), data, size, width_, height_, fps_)) {
			if (!outputs_.recorder) {
				failed_ = true;
				last_error_ = "live push rejected the native " + codec_name_ + " codec configuration";
				NC_LOGE("live push rejected %s CSD from %s (%zu bytes)", codec_name_.c_str(), source, size);
				return;
			}
			// The local recording keeps going; live push just has no RGB.
			NC_LOGW("live push rejected %s CSD from %s; recording locally only", codec_name_.c_str(), source);
		}
		rgb_configured_ = true;
	}

	void configure_from_output_format() {
		if (rgb_configured_ || !codec_) return;
		AMediaFormat *format = AMediaCodec_getOutputFormat(codec_);
		if (!format) return;
		std::vector<uint8_t> csd;
		for (const char *key : { "csd-0", "csd-1", "csd-2" }) {
			void *data = nullptr;
			size_t size = 0;
			if (AMediaFormat_getBuffer(format, key, &data, &size) && data && size > 0) {
				const auto *bytes = static_cast<const uint8_t *>(data);
				csd.insert(csd.end(), bytes, bytes + size);
			}
		}
		AMediaFormat_delete(format);
		if (!csd.empty()) configure_with_csd(csd.data(), csd.size(), "output format");
	}

	void drain(bool wait) {
		if (!codec_started_ || !codec_) return;
		for (;;) {
			AMediaCodecBufferInfo info{};
			const ssize_t index = AMediaCodec_dequeueOutputBuffer(codec_, &info, wait ? 20'000 : 0);
			if (index == AMEDIACODEC_INFO_TRY_AGAIN_LATER) return;
			if (index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
				configure_from_output_format();
				continue;
			}
			if (index < 0) continue;
			size_t capacity = 0;
			uint8_t *buffer = AMediaCodec_getOutputBuffer(codec_, static_cast<size_t>(index), &capacity);
			size_t offset = info.offset >= 0 ? static_cast<size_t>(info.offset) : 0;
			const size_t output_size = info.size > 0 ? static_cast<size_t>(info.size) : 0;
			if (offset > capacity || output_size > capacity - offset) {
				failed_ = true;
				last_error_ = "MediaCodec returned an invalid native RGB output buffer range";
			} else if (!buffer && output_size > 0) {
				failed_ = true;
				last_error_ = "MediaCodec returned a null native RGB output buffer";
			} else if (buffer && output_size > 0 && (info.flags & AMEDIACODEC_BUFFER_FLAG_CODEC_CONFIG)) {
				// Some vendor encoders do not expose csd-* on the output format and
				// instead return the complete codec setup as a flagged output buffer.
				configure_with_csd(buffer + offset, output_size, "codec-config buffer");
			} else if (buffer && output_size > 0) {
				if (!rgb_configured_) configure_from_output_format();
				if (!rgb_configured_ && !failed_) {
					failed_ = true;
					last_error_ = "native RGB encoder produced media before codec configuration";
				}
				if (failed_) {
					AMediaCodec_releaseOutputBuffer(codec_, static_cast<size_t>(index), false);
					return;
				}
				const int flags = (info.flags & kMediaCodecBufferFlagKeyFrame) ? kAvPacketFlagKey : 0;
				// Some encoders add a fixed offset to the first output PTS.  Remove it
				// and map the relative codec clock back onto the OpenXR/Godot clock.
				if (codec_output_origin_us_ < 0) codec_output_origin_us_ = info.presentationTimeUs;
				const int64_t relative_pts_us = std::max<int64_t>(0, info.presentationTimeUs - codec_output_origin_us_);
				const int64_t absolute_pts_us = source_origin_ns_ / 1'000 + relative_pts_us;
				if (source_origin_ns_ < 0) {
					failed_ = true;
					last_error_ = "native RGB encoder returned media before the first submitted frame";
				} else if (outputs_.recorder && !outputs_.recorder->write_rgb(buffer + offset, output_size,
						absolute_pts_us, packet_duration_us_, flags)) {
					failed_ = true;
					last_error_ = "native muxer rejected an encoded RGB packet";
				} else {
					if (outputs_.live) {
						// Live push is lossy by design: a refused packet is
						// counted, never fatal.
						if (outputs_.live->write_rgb(buffer + offset, output_size, absolute_pts_us,
									packet_duration_us_, flags)) {
							live_packets_++;
						} else {
							live_rejected_++;
						}
					}
					packets_written_++;
					encoded_packets_.push_back({ absolute_pts_us });
				}
			}
			if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) saw_eos_ = true;
			AMediaCodec_releaseOutputBuffer(codec_, static_cast<size_t>(index), false);
			if (failed_ || saw_eos_) return;
		}
	}

	void release() {
		if (display_ != EGL_NO_DISPLAY) {
			if (context_ != EGL_NO_CONTEXT && surface_ != EGL_NO_SURFACE) {
				eglMakeCurrent(display_, surface_, surface_, context_);
				if (textures_[0] || textures_[1]) glDeleteTextures(2, textures_.data());
				if (program_) glDeleteProgram(program_);
			}
			eglMakeCurrent(display_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
			if (surface_ != EGL_NO_SURFACE) eglDestroySurface(display_, surface_);
			if (context_ != EGL_NO_CONTEXT) eglDestroyContext(display_, context_);
			eglReleaseThread();
			eglTerminate(display_);
		}
		if (codec_) {
			if (codec_started_) AMediaCodec_stop(codec_);
			AMediaCodec_delete(codec_);
		}
		if (window_) ANativeWindow_release(window_);
		codec_ = nullptr;
		window_ = nullptr;
		codec_started_ = false;
		display_ = EGL_NO_DISPLAY;
		context_ = EGL_NO_CONTEXT;
		surface_ = EGL_NO_SURFACE;
	}

	AMediaCodec *codec_ = nullptr;
	ANativeWindow *window_ = nullptr;
	bool codec_started_ = false;
	bool rgb_configured_ = false;
	bool saw_eos_ = false;
	bool failed_ = false;
	int width_ = 0;
	int height_ = 0;
	int eye_width_ = 0;
	int fps_ = 30;
	int64_t source_origin_ns_ = -1;
	int64_t last_relative_pts_ns_ = -1;
	int64_t codec_output_origin_us_ = -1;
	int64_t packet_duration_us_ = 33'333;
	int64_t packets_written_ = 0;
	int64_t live_packets_ = 0;
	int64_t live_rejected_ = 0;
	std::deque<EncodedPacketEvent> encoded_packets_;
	std::string codec_name_;
	std::string last_error_;
	RgbOutputs outputs_;
	EGLDisplay display_ = EGL_NO_DISPLAY;
	EGLConfig egl_config_ = nullptr;
	EGLContext context_ = EGL_NO_CONTEXT;
	EGLSurface surface_ = EGL_NO_SURFACE;
	GLuint program_ = 0;
	GLint sampler_ = -1;
	std::array<GLuint, 2> textures_{ 0, 0 };
};

struct UploadedFrame {
	bool updated = false;
	XrTime capture_time = 0;
};

// Skipped: acquired but released unread because the delivered-rate gate
// would drop it, so the frame never costs a CPU->GPU upload.
enum class UploadResult { None, Uploaded, Dropped, Skipped };

struct HandSample {
	bool active = false;
	XrTime locate_time = 0;
	XrResult result = XR_ERROR_HANDLE_INVALID;
	uint32_t tracked_joint_count = 0;
	std::array<XrHandJointLocationEXT, XR_HAND_JOINT_COUNT_EXT> joints{};
};

struct TrackingSample {
	XrTime time = 0;
	XrPosef head_pose{};
	bool head_pose_valid = false;
	HandSample left_hand{};
	HandSample right_hand{};
};

bool location_has_position(XrSpaceLocationFlags flags) {
	return (flags & XR_SPACE_LOCATION_POSITION_VALID_BIT) != 0;
}

bool location_has_orientation(XrSpaceLocationFlags flags) {
	return (flags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT) != 0;
}

XrPosef pose_identity() {
	return { { 0.0f, 0.0f, 0.0f, 1.0f }, { 0.0f, 0.0f, 0.0f } };
}

XrQuaternionf quaternion_multiply(const XrQuaternionf &a, const XrQuaternionf &b) {
	return {
		a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
		a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
		a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
		a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
	};
}

void encode_u16(uint8_t *dst, uint16_t value) {
	dst[0] = static_cast<uint8_t>(value);
	dst[1] = static_cast<uint8_t>(value >> 8);
}

void encode_u32(uint8_t *dst, uint32_t value) {
	dst[0] = static_cast<uint8_t>(value);
	dst[1] = static_cast<uint8_t>(value >> 8);
	dst[2] = static_cast<uint8_t>(value >> 16);
	dst[3] = static_cast<uint8_t>(value >> 24);
}

void encode_f32(uint8_t *dst, float value) {
	std::memcpy(dst, &value, sizeof(value));
}

uint16_t godot_hand_flags(XrSpaceLocationFlags flags) {
	uint16_t out = 0;
	if (flags & XR_SPACE_LOCATION_ORIENTATION_VALID_BIT) out |= 1;
	if (flags & XR_SPACE_LOCATION_ORIENTATION_TRACKED_BIT) out |= 2;
	if (flags & XR_SPACE_LOCATION_POSITION_VALID_BIT) out |= 4;
	if (flags & XR_SPACE_LOCATION_POSITION_TRACKED_BIT) out |= 8;
	return out;
}

std::array<uint8_t, sizeof(double) * 7> pack_pose_binary(const XrPosef &pose) {
	const double values[7] = {
		static_cast<double>(pose.position.x),
		static_cast<double>(pose.position.y),
		static_cast<double>(pose.position.z),
		static_cast<double>(pose.orientation.x),
		static_cast<double>(pose.orientation.y),
		static_cast<double>(pose.orientation.z),
		static_cast<double>(pose.orientation.w),
	};
	std::array<uint8_t, sizeof(values)> out{};
	std::memcpy(out.data(), values, sizeof(values));
	return out;
}

bool pack_hand_hjnt(const HandSample &hand, std::array<uint8_t, kHjntPayloadBytes> &out) {
	if (!hand.active || hand.tracked_joint_count == 0) {
		return false;
	}
	encode_u32(out.data(), kHjntMagic);
	encode_u16(out.data() + 4, kHjntVersion);
	encode_u16(out.data() + 6, XR_HAND_JOINT_COUNT_EXT);
	constexpr float sqrt_half = 0.7071067811865475f;
	const XrQuaternionf bone_adjustment{ 0.0f, -sqrt_half, sqrt_half, 0.0f };
	uint8_t *dst = out.data() + kHjntHeaderBytes;
	for (uint16_t joint_index = 0; joint_index < XR_HAND_JOINT_COUNT_EXT; ++joint_index, dst += kHjntJointRecordBytes) {
		const XrHandJointLocationEXT &joint = hand.joints[joint_index];
		const XrQuaternionf rotation = quaternion_multiply(joint.pose.orientation, bone_adjustment);
		encode_u16(dst, joint_index);
		encode_u16(dst + 2, godot_hand_flags(joint.locationFlags));
		encode_f32(dst + 4, joint.radius);
		encode_f32(dst + 8, joint.pose.position.x);
		encode_f32(dst + 12, joint.pose.position.y);
		encode_f32(dst + 16, joint.pose.position.z);
		encode_f32(dst + 20, rotation.x);
		encode_f32(dst + 24, rotation.y);
		encode_f32(dst + 28, rotation.z);
		encode_f32(dst + 32, rotation.w);
	}
	return true;
}

bool locate_hand(const NativeRecordingPipeline::Config &config, XrHandTrackerEXT tracker, XrTime time, HandSample &out) {
	out.locate_time = time;
	if (!config.locate_hand_joints || tracker == XR_NULL_HAND_TRACKER_EXT || !config.base_space || time == 0) {
		return false;
	}
	XrHandJointsLocateInfoEXT locate_info{
		XR_TYPE_HAND_JOINTS_LOCATE_INFO_EXT,
		nullptr,
		config.base_space,
		time,
	};
	XrHandJointLocationsEXT locations{
		XR_TYPE_HAND_JOINT_LOCATIONS_EXT,
		nullptr,
		XR_FALSE,
		XR_HAND_JOINT_COUNT_EXT,
		out.joints.data(),
	};
	out.result = config.locate_hand_joints(tracker, &locate_info, &locations);
	out.active = XR_SUCCEEDED(out.result) && locations.isActive == XR_TRUE;
	out.tracked_joint_count = 0;
	if (XR_SUCCEEDED(out.result)) {
		for (const XrHandJointLocationEXT &joint : out.joints) {
			if (location_has_position(joint.locationFlags)) {
				++out.tracked_joint_count;
			}
		}
	}
	return out.tracked_joint_count > 0;
}

TrackingSample locate_tracking_sample(const NativeRecordingPipeline::Config &config, XrTime time) {
	TrackingSample sample{};
	sample.time = time;
	if (config.locate_space && config.view_space && config.base_space && time != 0) {
		XrSpaceLocation head_location{
			XR_TYPE_SPACE_LOCATION,
			nullptr,
			0,
			pose_identity(),
		};
		const XrResult result = config.locate_space(config.view_space, config.base_space, time, &head_location);
		if (XR_SUCCEEDED(result) &&
				location_has_position(head_location.locationFlags) &&
				location_has_orientation(head_location.locationFlags)) {
			sample.head_pose = head_location.pose;
			sample.head_pose_valid = true;
		}
	}
	locate_hand(config, config.left_hand_tracker, time, sample.left_hand);
	locate_hand(config, config.right_hand_tracker, time, sample.right_hand);
	return sample;
}

UploadResult acquire_and_upload(
		const NativeRecordingPipeline::Config &config,
		XrCameraCaptureSessionPICO camera,
		XrTime &last_capture_time,
			GLuint texture,
			std::vector<uint8_t> &staging,
			std::atomic<int64_t> &staging_metric,
			UploadedFrame &out,
			XrTime upload_from) {
	if (!camera) return UploadResult::None;
	XrCameraImageAcquireInfoPICO acquire_info{ XR_TYPE_CAMERA_IMAGE_ACQUIRE_INFO_PICO, nullptr, last_capture_time };
	XrCameraImagePICO image{ XR_TYPE_CAMERA_IMAGE_PICO, nullptr, 0, 0 };
	const XrResult acquired = config.acquire_camera(camera, &acquire_info, &image);
	if (acquired == XR_CAMERA_IMAGE_NO_UPDATE_PICO || XR_FAILED(acquired)) return UploadResult::None;
	if (image.captureTime < upload_from) {
		// Not due for delivery: release without reading the pixels.
		last_capture_time = image.captureTime;
		config.release_camera(camera, image.imageId);
		return UploadResult::Skipped;
	}

	XrCameraImageDataRawBufferPICO raw{
		XR_TYPE_CAMERA_IMAGE_DATA_RAW_BUFFER_PICO, nullptr, 0, 0, 0, 0, 0, 0, nullptr
	};
	const XrResult got = config.get_camera_data(
			camera, image.imageId, reinterpret_cast<XrCameraImageDataBaseHeaderPICO *>(&raw));
	UploadResult result = UploadResult::Dropped;
	if (XR_SUCCEEDED(got) && raw.buffer && raw.width == static_cast<uint32_t>(config.eye_width) &&
			raw.height == static_cast<uint32_t>(config.eye_height)) {
		uint32_t pixel_stride = raw.pixelStride ? raw.pixelStride : raw.bytesPerPixel;
		if (!pixel_stride) pixel_stride = 4;
		uint32_t row_stride = raw.stride ? raw.stride : raw.width * pixel_stride;
		const uint64_t required = static_cast<uint64_t>(row_stride) * (raw.height - 1) +
				static_cast<uint64_t>(pixel_stride) * (raw.width - 1) + std::min<uint32_t>(4, raw.bytesPerPixel ? raw.bytesPerPixel : 4);
		if (required <= raw.bufferSize) {
			const uint8_t *pixels = raw.buffer;
			if (pixel_stride != 4 || row_stride % 4 != 0) {
				staging.resize(static_cast<size_t>(raw.width) * raw.height * 4);
				for (uint32_t y = 0; y < raw.height; ++y) {
					for (uint32_t x = 0; x < raw.width; ++x) {
						const uint8_t *src = raw.buffer + static_cast<size_t>(y) * row_stride + static_cast<size_t>(x) * pixel_stride;
						uint8_t *dst = staging.data() + (static_cast<size_t>(y) * raw.width + x) * 4;
						dst[0] = src[0]; dst[1] = src[1]; dst[2] = src[2]; dst[3] = pixel_stride > 3 ? src[3] : 0xff;
					}
				}
				pixels = staging.data();
				row_stride = raw.width * 4;
				staging_metric.fetch_add(1, std::memory_order_relaxed);
			}
			glBindTexture(GL_TEXTURE_2D, texture);
			glPixelStorei(GL_UNPACK_ALIGNMENT, 1);
			glPixelStorei(GL_UNPACK_ROW_LENGTH, static_cast<GLint>(row_stride / 4));
			glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, raw.width, raw.height, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
			glPixelStorei(GL_UNPACK_ROW_LENGTH, 0);
			glBindTexture(GL_TEXTURE_2D, 0);
				if (glGetError() == GL_NO_ERROR) {
					last_capture_time = image.captureTime;
					out.updated = true;
					out.capture_time = image.captureTime;
					result = UploadResult::Uploaded;
				}
		}
	}
	// glTexSubImage2D consumes client memory before returning, so the runtime
	// buffer can be released here without a CPU-side PackedByteArray copy.
	config.release_camera(camera, image.imageId);
	return result;
}

bool write_frame_index(NativeMuxerApi &muxer, int eye, int64_t index, XrTime xr_time,
		int64_t godot_time_ns, int64_t encoded_pts_us, int width, int height, int64_t duration_us) {
	char json[512];
	const char *eye_name = eye == 0 ? "left" : "right";
	const int length = std::snprintf(json, sizeof(json),
			"{\"frame_index\":%lld,\"eye\":\"%s\",\"timestamp_ns\":%lld,"
			"\"camera_sensor_timestamp_ns\":%lld,\"sensor_timestamp_source\":\"openxr_clock_monotonic\","
			"\"camera_id\":\"openxr:%s\",\"width\":%d,\"height\":%d,\"raw_path\":\"\",\"planes\":[]}",
			static_cast<long long>(index), eye_name, static_cast<long long>(godot_time_ns),
			static_cast<long long>(xr_time), eye_name, width, height);
	if (length > 0 && static_cast<size_t>(length) < sizeof(json)) {
		return muxer.write_metadata(eye == 0 ? kTrackRgbFrameIndexLeft : kTrackRgbFrameIndexRight,
				reinterpret_cast<const uint8_t *>(json), static_cast<size_t>(length), encoded_pts_us, duration_us);
	}
	return false;
}

struct PendingFrameIndex {
	bool stereo = false;
	XrTime left_capture_time = 0;
	XrTime right_capture_time = 0;
	int64_t submitted_pts_us = 0;
	bool has_tracking_sample = false;
	TrackingSample tracking_sample{};
};

bool write_rgb_tracking_to_pose_tracks(NativeMuxerApi &muxer, const PendingFrameIndex &frame,
		const NativeRecordingPipeline::Config &config, std::string &error) {
	if (!config.rgb_tracking_sample_metadata || !frame.has_tracking_sample) {
		return true;
	}
	const int64_t left_godot_time_ns = frame.left_capture_time + config.xr_time_to_godot_ns;
	const int64_t pts_us = left_godot_time_ns / 1'000;
	if (config.rgb_tracking_sample_head && frame.tracking_sample.head_pose_valid) {
		const auto payload = pack_pose_binary(frame.tracking_sample.head_pose);
		if (!muxer.write_metadata(kTrackHeadPose, payload.data(), payload.size(), pts_us, kPoseSampleDurationUs)) {
			error = "failed to write RGB-synchronized head pose into SpatialMP4 head track";
			return false;
		}
	}
	if (config.rgb_tracking_sample_hands) {
		std::array<uint8_t, kHjntPayloadBytes> payload{};
		if (pack_hand_hjnt(frame.tracking_sample.left_hand, payload) &&
				!muxer.write_metadata(kTrackLeftHandJoints, payload.data(), payload.size(), pts_us, kHandSampleDurationUs)) {
			error = "failed to write RGB-synchronized left hand joints into SpatialMP4 hand track";
			return false;
		}
		if (pack_hand_hjnt(frame.tracking_sample.right_hand, payload) &&
				!muxer.write_metadata(kTrackRightHandJoints, payload.data(), payload.size(), pts_us, kHandSampleDurationUs)) {
			error = "failed to write RGB-synchronized right hand joints into SpatialMP4 hand track";
			return false;
		}
	}
	return true;
}

// `recorder` is null when no local recording runs: packets are still matched
// to their camera frames (startup confirmation, drop accounting) but no
// SpatialMP4 metadata is written.
bool flush_encoded_frame_indices(
		NativeSurfaceEncoder &encoder,
		NativeMuxerApi *recorder,
		std::deque<PendingFrameIndex> &pending,
		const NativeRecordingPipeline::Config &config,
		int64_t duration_us,
		int64_t &left_index,
		int64_t &right_index,
		int64_t &dropped_submissions,
		int64_t &written_packets,
		std::string &error) {
	EncodedPacketEvent packet;
	while (encoder.pop_encoded_packet(packet)) {
		if (pending.empty()) {
			error = "native RGB encoder produced a packet without a submitted camera frame";
			return false;
		}

		// MediaCodec output PTS is the authoritative link between an accepted
		// input Surface frame and the encoded access unit. Skip any submitted
		// frames the encoder dropped instead of inventing frame-index entries.
		size_t best_index = 0;
		int64_t best_delta = std::llabs(pending.front().submitted_pts_us - packet.pts_us);
		for (size_t i = 1; i < pending.size(); ++i) {
			const int64_t delta = std::llabs(pending[i].submitted_pts_us - packet.pts_us);
			if (delta < best_delta) {
				best_delta = delta;
				best_index = i;
			}
			if (pending[i].submitted_pts_us > packet.pts_us && delta > best_delta) break;
		}
		const int64_t match_tolerance_us = std::max<int64_t>(duration_us * 2, 5'000);
		if (best_delta > match_tolerance_us) {
			error = "native RGB encoded PTS did not match a submitted camera frame";
			return false;
		}
		for (size_t i = 0; i < best_index; ++i) pending.pop_front();
		dropped_submissions += static_cast<int64_t>(best_index);
		const PendingFrameIndex frame = pending.front();
		pending.pop_front();

		if (!recorder) {
			written_packets++;
			continue;
		}
		NativeMuxerApi &muxer = *recorder;
		const int64_t left_godot_time_ns = frame.left_capture_time + config.xr_time_to_godot_ns;
		if (!write_frame_index(muxer, 0, left_index, frame.left_capture_time,
				left_godot_time_ns, packet.pts_us, config.eye_width, config.eye_height, duration_us)) {
			error = "failed to write native left RGB frame-index metadata";
			return false;
		}
		if (!write_rgb_tracking_to_pose_tracks(muxer, frame, config, error)) {
			return false;
		}
		left_index++;
		if (frame.stereo) {
			const int64_t right_godot_time_ns = frame.right_capture_time + config.xr_time_to_godot_ns;
			if (!write_frame_index(muxer, 1, right_index, frame.right_capture_time,
					right_godot_time_ns, packet.pts_us, config.eye_width, config.eye_height, duration_us)) {
				error = "failed to write native right RGB frame-index metadata";
				return false;
			}
			right_index++;
		}
		written_packets++;
	}
	return true;
}

} // namespace

NativeRecordingPipeline::~NativeRecordingPipeline() {
	stop();
}

bool NativeRecordingPipeline::start(const Config &config) {
	stop();
	// A stopped worker can leave a final partial metrics interval behind.
	// Do not attribute it to the next recording session.
	(void)pop_metrics();
	if (!config.session || !config.left_camera || config.eye_width <= 0 ||
			config.eye_height <= 0 || !config.acquire_camera || !config.get_camera_data || !config.release_camera) {
		NC_LOGE("native pipeline rejected incomplete camera/OpenXR config");
		std::lock_guard<std::mutex> lock(state_mutex_);
		last_error_ = "native pipeline rejected incomplete camera/OpenXR config";
		return false;
	}
	const bool needs_head_tracking = config.rgb_tracking_sample_metadata && config.rgb_tracking_sample_head;
	const bool needs_hand_tracking = config.rgb_tracking_sample_metadata && config.rgb_tracking_sample_hands;
	if ((needs_head_tracking && (!config.base_space || !config.view_space || !config.locate_space)) ||
			(needs_hand_tracking && (!config.base_space || !config.locate_hand_joints ||
					config.left_hand_tracker == XR_NULL_HAND_TRACKER_EXT ||
					config.right_hand_tracker == XR_NULL_HAND_TRACKER_EXT))) {
		NC_LOGE("native pipeline rejected incomplete synchronized tracking config");
		std::lock_guard<std::mutex> lock(state_mutex_);
		last_error_ = "native pipeline rejected incomplete synchronized tracking config";
		return false;
	}
	config_ = config;
	{
		const int camera_fps = std::max(config.fps, 1);
		ceiling_fps_.store(config.max_fps > 0 ? std::min(config.max_fps, camera_fps) : camera_fps,
				std::memory_order_release);
	}
	{
		std::lock_guard<std::mutex> lock(state_mutex_);
		startup_complete_ = false;
		startup_success_ = false;
		last_error_.clear();
	}
	stop_requested_.store(false, std::memory_order_release);
	running_.store(false, std::memory_order_release);
	camera_thread_ = std::thread(&NativeRecordingPipeline::camera_loop, this);
	std::unique_lock<std::mutex> lock(state_mutex_);
	if (!startup_cv_.wait_for(lock, kStartupTimeout, [this]() { return startup_complete_; })) {
		last_error_ = "timed out waiting for native camera encoder startup";
		startup_complete_ = true;
		startup_success_ = false;
		lock.unlock();
		stop_requested_.store(true, std::memory_order_release);
		if (camera_thread_.joinable()) camera_thread_.join();
		NC_LOGE("%s", get_last_error().c_str());
		return false;
	}
	const bool success = startup_success_;
	lock.unlock();
	if (!success && camera_thread_.joinable()) camera_thread_.join();
	return success;
}

void NativeRecordingPipeline::stop() {
	stop_requested_.store(true, std::memory_order_release);
	if (camera_thread_.joinable()) camera_thread_.join();
	running_.store(false, std::memory_order_release);
}

bool NativeRecordingPipeline::is_running() const {
	return running_.load(std::memory_order_acquire) && !stop_requested_.load(std::memory_order_acquire);
}

bool NativeRecordingPipeline::set_rate(int fps, int bitrate) {
	const int ceiling = ceiling_fps_.load(std::memory_order_acquire);
	if (!is_running() || ceiling <= 0 || fps <= 0 || fps > ceiling) {
		return false;
	}
	rate_fps_.store(fps, std::memory_order_relaxed);
	rate_bitrate_.store(bitrate, std::memory_order_relaxed);
	rate_generation_.fetch_add(1, std::memory_order_acq_rel);
	return true;
}

int NativeRecordingPipeline::max_delivered_fps() const {
	return is_running() ? ceiling_fps_.load(std::memory_order_acquire) : 0;
}

NativeRecordingPipeline::Metrics NativeRecordingPipeline::pop_metrics() {
	Metrics out;
	out.camera_left = metric_camera_left_.exchange(0);
	out.camera_right = metric_camera_right_.exchange(0);
	out.camera_dropped = metric_camera_dropped_.exchange(0);
	out.staging_copies = metric_staging_copies_.exchange(0);
	out.encoded_frames = metric_encoded_frames_.exchange(0);
	out.encoded_packets = metric_encoded_packets_.exchange(0);
	out.rate_gated = metric_rate_gated_.exchange(0);
	out.upload_skipped = metric_upload_skipped_.exchange(0);
	out.live_packets = metric_live_packets_.exchange(0);
	out.live_rejected = metric_live_rejected_.exchange(0);
	return out;
}

std::string NativeRecordingPipeline::get_last_error() const {
	std::lock_guard<std::mutex> lock(state_mutex_);
	return last_error_;
}

void NativeRecordingPipeline::complete_startup(bool success, const std::string &error) {
	{
		std::lock_guard<std::mutex> lock(state_mutex_);
		if (startup_complete_) return;
		startup_success_ = success;
		startup_complete_ = true;
		if (!error.empty()) last_error_ = error;
	}
	startup_cv_.notify_all();
}

void NativeRecordingPipeline::fail_runtime(const std::string &error) {
	{
		std::lock_guard<std::mutex> lock(state_mutex_);
		last_error_ = error;
	}
	running_.store(false, std::memory_order_release);
	NC_LOGE("%s", error.c_str());
}

void NativeRecordingPipeline::camera_loop() {
	pthread_setname_np(pthread_self(), "PicoNativeRgb");
	// Outputs: the local SpatialMP4 writer and/or the JVM sinks (live push).
	// A capture that only pushes has no writer; one that only records has no
	// JVM sink. Either alone is enough to run.
	NativeMuxerApi muxer;
	NativeLivePushApi live;
	const bool record = muxer.resolve() && muxer.active();
	const bool push = live.resolve() && live.active();
	if (!record && !push) {
		complete_startup(false, "native camera worker started without an active RGB output "
								"(no SpatialMP4 writer and no live push sink)");
		return;
	}
	RgbOutputs outputs;
	outputs.recorder = record ? &muxer : nullptr;
	outputs.live = push ? &live : nullptr;

	// The camera runs at config_.fps; at most `ceiling_fps` of its frames are
	// delivered (the declared rate), and the delivered rate may move within
	// 1..ceiling while running. The encoder's rate control is configured for
	// the ceiling, as on Quest where the capture runs at the ceiling.
	const int camera_fps = std::max(config_.fps, 1);
	const int ceiling_fps = config_.max_fps > 0 ? std::min(config_.max_fps, camera_fps) : camera_fps;
	const int ceiling_bitrate = std::max(config_.bitrate, 1);
	auto codec_bitrate_for = [&](int fps, int bitrate) {
		const int64_t target = bitrate > 0 ? bitrate : ceiling_bitrate;
		// Rate control budgets bits per frame at the ceiling rate; scale so
		// the delivered frames average the requested bitrate.
		return static_cast<int>(std::min<int64_t>(target * ceiling_fps / std::max(fps, 1), INT32_MAX));
	};
	int delivered_fps = config_.target_fps > 0 ? std::min(config_.target_fps, ceiling_fps) : ceiling_fps;
	int delivered_bitrate = config_.target_bitrate;
	uint32_t applied_generation = rate_generation_.load(std::memory_order_acquire);

	NativeSurfaceEncoder encoder;
	const int encoded_width = config_.stereo ? config_.eye_width * 2 : config_.eye_width;
	if (!encoder.start(encoded_width, config_.eye_height, config_.eye_width, ceiling_fps,
				codec_bitrate_for(delivered_fps, delivered_bitrate), config_.codec, outputs)) {
		complete_startup(false, "native camera encoder initialization failed");
		return;
	}
	RateGate gate;
	gate.set_target_fps(delivered_fps);
	encoder.set_packet_duration_us(gate.interval_us());
	// Below the ceiling the encoder's own keyframe interval (counted in
	// frames at the ceiling rate) stretches, so request one per second of
	// delivered frames; a rate change asks for one right away.
	int keyframe_every = delivered_fps < ceiling_fps ? delivered_fps : 0;
	int delivered_since_sync = 0;
	bool sync_pending = false;
	NC_LOGI("native RGB outputs: recorder=%d live_push=%d camera=%d fps ceiling=%d fps delivered=%d fps bitrate=%d",
			record ? 1 : 0, push ? 1 : 0, camera_fps, ceiling_fps, delivered_fps,
			delivered_bitrate > 0 ? delivered_bitrate : ceiling_bitrate);
	running_.store(true, std::memory_order_release);

	XrTime left_last = 0;
	XrTime right_last = 0;
	UploadedFrame left;
	UploadedFrame right;
	std::vector<uint8_t> left_staging;
	std::vector<uint8_t> right_staging;
	int64_t left_index = 0;
	int64_t right_index = 0;
	int64_t reported_packets = 0;
	int64_t total_uploaded = 0;
	int64_t total_upload_skipped = 0;
	int64_t reported_live_packets = 0;
	int64_t reported_live_rejected = 0;
	std::deque<PendingFrameIndex> pending_indices;
	bool startup_signaled = false;
	bool pipeline_failed = false;
	auto last_camera_activity = std::chrono::steady_clock::now();
	auto last_packet_activity = last_camera_activity;

	auto report_failure = [&](const std::string &error) {
		pipeline_failed = true;
		if (!startup_signaled) {
			complete_startup(false, error);
		} else {
			fail_runtime(error);
		}
	};
	auto process_encoded_packets = [&]() -> bool {
		int64_t dropped_submissions = 0;
		int64_t written_packets = 0;
		std::string error;
		if (!flush_encoded_frame_indices(encoder, outputs.recorder, pending_indices,
					config_, gate.interval_us(),
					left_index, right_index, dropped_submissions, written_packets, error)) {
			report_failure(error);
			return false;
		}
		if (dropped_submissions > 0) {
			metric_camera_dropped_.fetch_add(dropped_submissions, std::memory_order_relaxed);
		}
		const int64_t packets = encoder.packets_written();
		if (packets > reported_packets) {
			metric_encoded_packets_.fetch_add(packets - reported_packets, std::memory_order_relaxed);
			reported_packets = packets;
		}
		metric_live_packets_.fetch_add(encoder.live_packets() - reported_live_packets, std::memory_order_relaxed);
		reported_live_packets = encoder.live_packets();
		metric_live_rejected_.fetch_add(encoder.live_rejected() - reported_live_rejected, std::memory_order_relaxed);
		reported_live_rejected = encoder.live_rejected();
		if (written_packets > 0) {
			last_packet_activity = std::chrono::steady_clock::now();
			if (!startup_signaled) {
				startup_signaled = true;
				complete_startup(true, "");
				NC_LOGI("native camera startup confirmed after first encoded RGB packet and frame index");
			}
		}
		return true;
	};
	// A delivered-rate change from set_rate(): no camera or encoder restart.
	auto apply_rate_change = [&]() {
		const uint32_t generation = rate_generation_.load(std::memory_order_acquire);
		if (generation == applied_generation) return;
		applied_generation = generation;
		delivered_fps = std::clamp(rate_fps_.load(std::memory_order_relaxed), 1, ceiling_fps);
		delivered_bitrate = rate_bitrate_.load(std::memory_order_relaxed);
		gate.set_target_fps(delivered_fps);
		encoder.set_packet_duration_us(gate.interval_us());
		const int codec_bitrate = codec_bitrate_for(delivered_fps, delivered_bitrate);
		encoder.set_bitrate(codec_bitrate);
		keyframe_every = delivered_fps < ceiling_fps ? delivered_fps : 0;
		sync_pending = true;
		NC_LOGI("native RGB delivered rate %d fps of ceiling %d fps (camera %d fps), bitrate %d (codec %d)",
				delivered_fps, ceiling_fps, camera_fps,
				delivered_bitrate > 0 ? delivered_bitrate : ceiling_bitrate, codec_bitrate);
	};
	// Encodes one camera frame (pair) if the delivered-rate gate lets it
	// through. False when the pipeline failed.
	auto submit_frame = [&](bool stereo, XrTime left_time, XrTime right_time) -> bool {
		const int64_t pts = (stereo ? std::min(left_time, right_time) : left_time) + config_.xr_time_to_godot_ns;
		if (!gate.accept(pts)) {
			metric_rate_gated_.fetch_add(1, std::memory_order_relaxed);
			return true;
		}
		if (sync_pending || (keyframe_every > 0 && delivered_since_sync >= keyframe_every)) {
			sync_pending = false;
			delivered_since_sync = 0;
			encoder.request_sync_frame();
		}
		delivered_since_sync++;
		// Synchronized tracking samples only feed SpatialMP4 metadata tracks.
		const bool need_tracking_sample = record && config_.rgb_tracking_sample_metadata;
		TrackingSample tracking{};
		if (need_tracking_sample) {
			tracking = locate_tracking_sample(config_, left_time);
		}
		if (!encoder.present(stereo, pts)) {
			report_failure(encoder.last_error().empty()
					? (stereo ? "native camera encoder failed to present a stereo frame"
							  : "native camera encoder failed to present a mono frame")
					: encoder.last_error());
			return false;
		}
		metric_encoded_frames_.fetch_add(1, std::memory_order_relaxed);
		pending_indices.push_back({ stereo, left_time, stereo ? right_time : 0, pts / 1'000,
				need_tracking_sample, tracking });
		return process_encoded_packets();
	};

	while (!stop_requested_.load(std::memory_order_acquire)) {
		if (record && !muxer.active()) {
			report_failure("SpatialMP4 writer became inactive while native camera recording was running");
			break;
		}
		if (!record && !live.active()) {
			report_failure("live push output became inactive while the native camera was streaming");
			break;
		}
		apply_rate_change();
		bool did_work = false;
		// Frames the gate would drop are released before their pixels are
		// uploaded (at 4 of 30 fps that is ~87% of the camera frames).
		const int64_t earliest_ns = gate.earliest_accepted_ns(kMaxStereoDeltaNs);
		const XrTime upload_from = earliest_ns == INT64_MIN ? INT64_MIN : earliest_ns - config_.xr_time_to_godot_ns;
		auto count_camera_frame = [&](UploadResult result, std::atomic<int64_t> &eye_metric) {
			if (result == UploadResult::Uploaded || result == UploadResult::Skipped) {
				did_work = true;
				last_camera_activity = std::chrono::steady_clock::now();
				eye_metric.fetch_add(1, std::memory_order_relaxed);
			}
			if (result == UploadResult::Uploaded) {
				total_uploaded++;
			} else if (result == UploadResult::Skipped) {
				total_upload_skipped++;
				metric_upload_skipped_.fetch_add(1, std::memory_order_relaxed);
			}
		};
		const UploadResult left_result = acquire_and_upload(config_, config_.left_camera, left_last,
				encoder.texture(0), left_staging, metric_staging_copies_, left, upload_from);
		count_camera_frame(left_result, metric_camera_left_);
		if (left_result == UploadResult::Dropped) {
			metric_camera_dropped_.fetch_add(1, std::memory_order_relaxed);
		}

		if (config_.stereo) {
			const UploadResult right_result = acquire_and_upload(config_, config_.right_camera, right_last,
					encoder.texture(1), right_staging, metric_staging_copies_, right, upload_from);
			count_camera_frame(right_result, metric_camera_right_);
			if (right_result == UploadResult::Dropped) {
				metric_camera_dropped_.fetch_add(1, std::memory_order_relaxed);
			}
			if (left.updated && right.updated) {
				const int64_t delta = std::llabs(left.capture_time - right.capture_time);
				if (delta <= kMaxStereoDeltaNs) {
					left.updated = false;
					right.updated = false;
					if (!submit_frame(true, left.capture_time, right.capture_time)) break;
				} else if (left.capture_time < right.capture_time) {
					left.updated = false;
					metric_camera_dropped_.fetch_add(1, std::memory_order_relaxed);
				} else {
					right.updated = false;
					metric_camera_dropped_.fetch_add(1, std::memory_order_relaxed);
				}
			}
		} else if (left.updated) {
			left.updated = false;
			if (!submit_frame(false, left.capture_time, 0)) break;
		}
		if (!encoder.poll()) {
			report_failure(encoder.last_error().empty()
					? "native RGB encoder failed while draining output"
					: encoder.last_error());
			break;
		}
		if (!process_encoded_packets()) break;
		const auto now = std::chrono::steady_clock::now();
		if (startup_signaled && now - last_camera_activity > kRuntimeCameraIdleTimeout) {
			report_failure("native OpenXR camera produced no frames for 2 seconds");
			break;
		}
		// A low delivered rate spaces packets out; allow three intervals.
		const auto packet_idle_timeout = std::max<std::chrono::steady_clock::duration>(
				kRuntimeEncoderIdleTimeout, std::chrono::microseconds(gate.interval_us() * 3));
		if (startup_signaled && now - last_packet_activity > packet_idle_timeout) {
			report_failure("native RGB encoder produced no packets while camera frames kept arriving");
			break;
		}
		if (!did_work) std::this_thread::sleep_for(std::chrono::milliseconds(1));
	}
	const bool finish_ok = encoder.finish();
	if (finish_ok || encoder.packets_written() > reported_packets) {
		(void)process_encoded_packets();
	}
	if (!finish_ok && !pipeline_failed) {
		report_failure(encoder.last_error().empty()
				? "native RGB encoder failed while finalizing"
				: encoder.last_error());
	}
	if (!pending_indices.empty()) {
		metric_camera_dropped_.fetch_add(static_cast<int64_t>(pending_indices.size()), std::memory_order_relaxed);
	}
	if (!startup_signaled && !pipeline_failed) {
		const std::string existing_error = get_last_error();
		complete_startup(false, existing_error.empty()
				? "native camera stopped before its first encoded RGB packet"
				: existing_error);
	}
	running_.store(false, std::memory_order_release);
	NC_LOGI("native camera worker stopped: eye frames uploaded=%lld skipped_before_upload=%lld encoded packets=%lld",
			static_cast<long long>(total_uploaded), static_cast<long long>(total_upload_skipped),
			static_cast<long long>(encoder.packets_written()));
}
