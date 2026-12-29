#pragma once

#include <atomic>
#include <cmath>

// WebRTC AudioBuffer exposes FloatS16 samples. No locks, allocations or
// platform messages on the 10 ms capture/render threads.
class GainStage {
 public:
  explicit GainStage(bool capture) : capture_(capture) {}

  void SetThreshold(int db) { threshold_.store(32768.f * std::pow(10.f, db / 20.f)); }
  void EnableGate(bool enabled) { gate_.store(enabled); }

  void Set(int percent) { gain_.store(percent * 0.01f); }

  void Process(float* data, int count, bool meter = true) {
    if (!data || count <= 0) return;
    const float gain = gain_.load();
    float peak = 0;
    const bool gated = capture_ && gate_.load();
    if (!meter && !gated) {
      was_gated_ = false;
      envelope_ = 1.f;
      hold_ = 0;
      if (gain == 1.f) return;
      if (gain <= 1.f) {
        for (int i = 0; i < count; ++i) data[i] *= gain;
        return;
      }
    }
    // WebRTC capture blocks are 10 ms. Require sustained energy, not
    // a single peak. Reject sparse impacts and very noisy transients.
    if (gated) {
      float power = 0, top = 0;
      int crosses = 0;
      for (int i = 0; i < count; ++i) {
        const float x = data[i];
        power += x * x;
        if (std::abs(x) > top) top = std::abs(x);
        if (i && (x < 0) != (data[i-1] < 0)) ++crosses;
      }
      const float energy = power / count;
      const float limit = threshold_.load();
      const bool voiced = energy >= limit * limit && top * top < energy * 36.f &&
                          crosses * 10 < count * 4;
      if (!was_gated_) { envelope_ = 0; hold_ = 0; streak_ = 0; }
      if (!voiced) streak_ = 0;
      else if (streak_ < 3) ++streak_;
      if (streak_ == 3 || (voiced && hold_ > 0)) hold_ = 22;
    } else { hold_ = 0; envelope_ = 1.f; }
    was_gated_ = gated;
    const float target = hold_ > 0 ? 1.f : 0.f;
    if (hold_ > 0) --hold_;
    const float step = (target - envelope_) / count;
    for (int i = 0; i < count; ++i) {
      const float input = data[i];
      if (gated) envelope_ += step;
      float out = input * gain * envelope_;
      if (gain > 1.0f) {
        const float excess = std::abs(out) - 26214.4f;
        if (excess > 0) {
          out = std::copysign(26214.4f + excess / (1 + excess / 6553.6f), out);
        }
      }
      data[i] = out;
      if (meter) {
        const float value = std::abs(capture_ ? out : input);
        if (value > peak) peak = value;
      }
    }
    if (gated) envelope_ = target;
    if (!meter) return;
    float old = peak_.load();
    while (old < peak && !peak_.compare_exchange_weak(old, peak)) {}
  }

  // Negative indicates no callback in this polling interval.
  double Read() {
    const float peak = peak_.exchange(-1.0f);
    return peak < 0 ? -1.0 : peak / 32768.0;
  }

 private:
  const bool capture_;
  std::atomic<bool> gate_{false};
  std::atomic<float> threshold_{164.23f};
  bool was_gated_ = false;
  int streak_ = 0;
  int hold_ = 0;
  float envelope_ = 1.f;
  std::atomic<float> gain_{1.0f};
  std::atomic<float> peak_{-1.0f};
};
