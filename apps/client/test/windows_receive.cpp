// In-memory PCM only. Never open a Windows audio device.
#include <windows.h>
#include <cassert>
#include <string>
#include "../windows/runner/voice_level.h"
#include "../windows/runner/output_status.h"

int main() {
  VoiceLevel meter;
  for (const int side : {0, 1}) {
    std::array<int16_t, 8> stereo{};
    stereo[side] = -32768;
    stereo[2 + side] = 1024;
    const auto original = stereo;
    meter.OnData(stereo.data(), 16, 48000, 2, 4);
    assert(stereo == original);
    assert(VoiceLevel::ReadReceivePeak() == 1.0);
    assert(meter.Read() > 0);  // Reading the master didn't drain member activity.
    assert(VoiceLevel::ReadReceivePeak() < 0);
  }
  assert(std::string(vox::SilentSide(0, .5f)) == "left");
  assert(std::string(vox::SilentSide(.5f, 0)) == "right");
  assert(!vox::SilentSide(.4f, .6f));
  assert(!vox::SilentSide(0, 0));
}
