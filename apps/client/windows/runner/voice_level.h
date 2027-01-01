#pragma once
#include <array>
#include <atomic>
#include <cstdint>
#include "rtc_audio_track.h"

// Audio callbacks only update a small counter. Track ownership and sink
// registration stay on the platform thread. Slots outlive any individual call.
class VoiceLevel final : public libwebrtc::AudioTrackSink {
 public:
  inline static std::atomic<bool> hidden{false};
  static double ReadReceivePeak() {
    const int peak = receive_peak_.exchange(-1, std::memory_order_relaxed);
    return peak < 0 ? -1.0 : peak / 32768.0;
  }
  bool Active() const { return track_.get() != nullptr; }
  std::string TrackId() const { return track_->id().std_string(); }
  void Start(libwebrtc::scoped_refptr<libwebrtc::RTCMediaTrack> track) {
    track_ = track;
    peak_.store(-1, std::memory_order_relaxed);
    Audio()->AddSink(this);
  }
  void Stop() {
    if (!Active()) return;
    Audio()->RemoveSink(this);
    track_ = nullptr;
  }
  int Read() {
    return peak_.exchange(0, std::memory_order_relaxed);
  }
  void OnData(const void* data, int bits, int, size_t channels, size_t frames) override {
    if (hidden.load(std::memory_order_relaxed) || !data ||
        bits != 16 || !frames || !channels) return;
    const int16_t* pcm = static_cast<const int16_t*>(data);
    uint64_t sum = 0;
    int amplitude = 0;
    const size_t n=frames*channels;
    for (size_t i=0; i<n; ++i) {
      const int x=pcm[i];
      const int magnitude = x < 0 ? -x : x;
      if (magnitude > amplitude) amplitude = magnitude;
      sum+=static_cast<uint64_t>(x*x);
    }
    int high = receive_peak_.load(std::memory_order_relaxed);
    while (high < amplitude && !receive_peak_.compare_exchange_weak(
        high, amplitude, std::memory_order_relaxed)) {}
    const int energy=static_cast<int>(sum/n);
    int prev=peak_.load(std::memory_order_relaxed);
    while (prev<energy && !peak_.compare_exchange_weak(prev,energy,std::memory_order_relaxed)) {}
  }
 private:
  inline static std::atomic<int> receive_peak_{-1};
  libwebrtc::RTCAudioTrack* Audio() {
    return static_cast<libwebrtc::RTCAudioTrack*>(track_.get());
  }
  libwebrtc::scoped_refptr<libwebrtc::RTCMediaTrack> track_;
  std::atomic<int> peak_{-1};
};
