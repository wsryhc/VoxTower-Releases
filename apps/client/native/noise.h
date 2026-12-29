#pragma once
#include <atomic>
#include <chrono>
#include <cmath>
#include "rnnoise.h"
extern "C" void vox_reset(DenoiseState*);

// One producer (capture callback), one controller. Never allocate on the audio thread.
class VoiceFilter {
 public:
  ~VoiceFilter() { if (state_) rnnoise_destroy(state_); }
  void Set(int mode) {
    if (mode && !state_) {
      state_=rnnoise_create(nullptr);
      float silence[480]{};
      rnnoise_process_frame(state_,silence,silence);
    }
    reset_.store(true);
    setting_.store(mode);
    if (!mode) status_.store(0);
  }
  int Status() const { return status_.load(); }
  int Cost() const { return cost_.load(); }
  void Process(float* samples, int n) {
    const int mode=setting_.load();
    if(reset_.exchange(false) || mode!=last_ || n!=size_) {
      if(mode) vox_reset(state_);
      last_=mode; size_=n; overloaded_=false; total_=frames_=0;
    }
    if (!mode || !samples || overloaded_) return;
    if (n!=480 && n!=320 && n!=160) { status_.store(-2); return; }
    using Clock=std::chrono::steady_clock;
    auto start=Clock::now();
    // WebRTC delivers 10 ms FloatS16 mono blocks. Convert lower rates for the model.
    if(n==480) {
      rnnoise_process_frame(state_,samples,samples);
    } else {
      float block[480];
      for(int i=0;i<480;i++) {
        int p=i*n/480, next=p+1<n?p+1:p;
        block[i]=samples[p]+(samples[next]-samples[p])*float(i*n%480)/480.f;
      }
      rnnoise_process_frame(state_,block,block);
      for(int i=0;i<n;i++) samples[i]=block[i*480/n];
    }
    const int us=static_cast<int>(std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-start).count());
    total_+=us;
    status_.store(1);
    if(++frames_==32 || (frames_>=4 && total_>frames_*6000)) {
      cost_.store(total_/frames_);
      if(mode==1 && total_>frames_*2000) { overloaded_=true; status_.store(-1); }
      frames_=total_=0;
    }
  }
 private:
  DenoiseState* state_=nullptr;
  std::atomic<bool> reset_{false};
  std::atomic<int> setting_{0},status_{0},cost_{0};
  int last_=0,size_=0,total_=0,frames_=0;
  bool overloaded_=false;
};
