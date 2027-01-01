#include "flutter_webrtc/flutter_web_r_t_c_plugin.h"
#include "flutter_webrtc.h"
#include "gain_stage.h"
#include "audio_board.h"
#include "noise.h"
#include "voice_level.h"
#include "output_status.h"
#include <windows.h>
#include <dpapi.h>
#include <mmsystem.h>

namespace {
VoiceFilter noise;
std::array<VoiceLevel,32> meters;
class AudioProcessor final : public libwebrtc::RTCAudioProcessing::CustomProcessing {
 public:
  void Initialize(int, int) override {}
  void Reset(int) override {}
  void Release() override {}
  void Process(int, int frames, int size, float* data) override {
    // The plugin supplies channel 0 only, sized in float samples.
    const int samples = frames < size ? frames : size;
    noise.Process(data, samples);
    stage.Process(data, samples, !VoiceLevel::hidden.load(std::memory_order_relaxed));
    board::Mix(data, samples);
  }
  GainStage stage{true};
};

// The WebRTC plugin owns its audio engine for the process lifetime.
// Its custom processing callbacks are borrowed, not owned.
AudioProcessor capture;
}  // namespace

extern "C" __declspec(dllexport) int32_t VoxReadEnergy(int32_t slot) {
  if (slot<0 || slot>=static_cast<int>(meters.size())) return -1;
  return meters[slot].Read();
}
extern "C" __declspec(dllexport) void VoxDetachMeters() {
  board::Stop();
  for(auto& meter:meters) meter.Stop();
}

extern "C" __declspec(dllexport) void VoxWindowHidden(bool hidden) {
  VoiceLevel::hidden.store(hidden, std::memory_order_relaxed);
  if (hidden) {
    capture.stage.Read();
    VoiceLevel::ReadReceivePeak();
    for (auto& meter : meters) meter.Read();
  }
}

extern "C" __declspec(dllexport) void VoxRegisterAudio(flutter::BinaryMessenger* messenger) {
  MethodChannel channel(messenger, "voxtower/audio", &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([installed = false](const MethodCall& call,
      std::unique_ptr<MethodResult> result) mutable {
    const auto& name = call.method_name();
    if (name == "boardSources") {
      EncodableMap sources;
      for (const auto& item : board::Sources())
        sources.emplace(EncodableValue(item.first), EncodableValue(item.second));
      return result->Success(EncodableValue(sources));
    }
    if (name == "boardShare" || name == "boardRecord") {
      auto* id = std::get_if<std::string>(call.arguments());
      if (!id || !board::Start(*id, name == "boardRecord")) return result->Error("source");
      return result->Success();
    }
    if (name == "boardTake") return result->Success(EncodableValue(board::Take()));
    if (name == "boardStatus") return result->Success(EncodableValue(board::Status()));
    if (name == "boardStop") {
      board::Stop();
      return result->Success();
    }
    if (name == "boardVolume") {
      auto* v = std::get_if<int>(call.arguments());
      if (!v || *v < 0 || *v > 100) return result->Error("volume");
      board::Volume(*v);
      return result->Success();
    }
    if (name == "boardPlay") {
      auto* bytes = std::get_if<std::vector<uint8_t>>(call.arguments());
      if (!bytes || bytes->empty() || bytes->size() > 1440000 || bytes->size()%2)
        return result->Error("pcm");
      board::Play(*bytes);
      return result->Success();
    }
    if (name == "receiverGain") {
      const auto* args = std::get_if<EncodableList>(call.arguments());
      if (!args || args->size() != 2) return result->Error("args");
      const auto* id = std::get_if<std::string>(&args->at(0));
      const auto* gain = std::get_if<double>(&args->at(1));
      if (!id || !gain || !(*gain >= 0 && *gain <= 3)) return result->Error("range");
      auto* plugin = FlutterWebRTCPluginSharedInstance();
      auto* pc = plugin ? plugin->PeerConnectionForId(*id) : nullptr;
      if (!pc) return result->Error("connection");
      bool found = false, ok = true;
      auto receivers = pc->receivers();
      for (const auto& receiver : receivers.std_vector()) {
        auto track = receiver->track();
        if (!track.get() || track->kind().std_string() != "audio") continue;
        found = true;
        // Stop playback at the receiver, before any device-specific stereo mix.
        auto* audio = static_cast<libwebrtc::RTCAudioTrack*>(track.get());
        const bool enabled = *gain > 0;
        if (audio->enabled() != enabled && !audio->set_enabled(enabled)) ok = false;
        audio->SetVolume(*gain);
      }
      if (!found || !ok) return result->Error("receiver");
      return result->Success();
    }
    if (call.method_name()=="reclaimIdleMemory") {
      // Release free heap blocks only. Never force live pages out of RAM.
      HEAP_OPTIMIZE_RESOURCES_INFORMATION info = {
          HEAP_OPTIMIZE_RESOURCES_CURRENT_VERSION, 0};
      if (!HeapSetInformation(nullptr, HeapOptimizeResources, &info, sizeof(info))) {
        return result->Error("heap");
      }
      return result->Success();
    } else if (call.method_name()=="meterTracks") {
      EncodableList ids;
      for (const auto& meter : meters) {
        if (meter.Active()) ids.emplace_back(meter.TrackId());
      }
      return result->Success(EncodableValue(ids));
    } else if (call.method_name()=="trackRegistered") {
      auto* id=std::get_if<std::string>(call.arguments());
      auto* plugin=FlutterWebRTCPluginSharedInstance();
      if(!id || !plugin) return result->Error("track");
      return result->Success(EncodableValue(plugin->MediaTrackForId(*id).get() != nullptr));
    } else if (call.method_name()=="attachMeter") {
      auto* id=std::get_if<std::string>(call.arguments());
      auto* plugin=FlutterWebRTCPluginSharedInstance();
      if(!id || !plugin)return result->Error("meter");
      auto track=plugin->MediaTrackForId(*id);
      if(!track.get() || track->kind().std_string()!="audio")return result->Error("track");
      for(int i=0;i<static_cast<int>(meters.size());++i){
        if(meters[i].Active())continue;
        meters[i].Start(track);
        return result->Success(EncodableValue(i));
      }
      return result->Error("meter limit");
    } else if (call.method_name()=="detachMeter") {
      auto* slot=std::get_if<int>(call.arguments());
      if(!slot||*slot<0||*slot>=static_cast<int>(meters.size()))return result->Error("meter");
      meters[*slot].Stop();
      return result->Success();
    } else if (call.method_name() == "playCue") {
      auto* bytes = std::get_if<std::vector<uint8_t>>(call.arguments());
      if (!bytes || bytes->size()<46 || bytes->size()>160044) return result->Error("cue");
      static std::vector<uint8_t> sound;
      PlaySoundW(nullptr,nullptr,0);
      sound=*bytes;
      if(!PlaySoundW(reinterpret_cast<LPCWSTR>(sound.data()),nullptr,SND_MEMORY|SND_ASYNC|SND_NODEFAULT))
        return result->Error("cue");
      return result->Success();
    }
    if (call.method_name() == "seal" || call.method_name() == "unseal") {
      const auto* data = std::get_if<std::vector<uint8_t>>(call.arguments());
      if (!data || data->empty() || data->size() > 4 * 1024 * 1024) return result->Error("args");
      DATA_BLOB source{static_cast<DWORD>(data->size()), const_cast<BYTE*>(data->data())};
      DATA_BLOB output{};
      const BOOL ok = call.method_name() == "seal"
          ? CryptProtectData(&source, L"VoxTower", nullptr, nullptr, nullptr,
                             CRYPTPROTECT_UI_FORBIDDEN, &output)
          : CryptUnprotectData(&source, nullptr, nullptr, nullptr, nullptr,
                               CRYPTPROTECT_UI_FORBIDDEN, &output);
      if (!ok) return result->Error("credential");
      result->Success(EncodableValue(std::vector<uint8_t>(output.pbData, output.pbData + output.cbData)));
      SecureZeroMemory(output.pbData, output.cbData);
      LocalFree(output.pbData);
    } else if (call.method_name() == "noise") {
      auto* mode = std::get_if<int>(call.arguments());
      if (!mode || *mode<0 || *mode>2) return result->Error("noise");
      noise.Set(*mode);
      result->Success();
    } else if (call.method_name() == "noiseStatus") {
      result->Success(EncodableValue(EncodableList{EncodableValue(noise.Status()),EncodableValue(noise.Cost())}));
    } else if (call.method_name() == "threshold") {
      const auto* db = std::get_if<int>(call.arguments());
      if (!db || *db < -60 || *db > -24) return result->Error("threshold");
      capture.stage.SetThreshold(*db);
      result->Success();
    } else if (call.method_name() == "gate") {
      const auto* enabled = std::get_if<bool>(call.arguments());
      if (!enabled) return result->Error("args");
      capture.stage.EnableGate(*enabled);
      result->Success();
    } else if (call.method_name() == "mix") {
      const auto* values = std::get_if<EncodableList>(call.arguments());
      if (!values || values->size() != 2) return result->Error("args");
      const int* input = std::get_if<int>(&values->at(0));
      const int* output = std::get_if<int>(&values->at(1));
      if (!input || !output || *input < 0 || *input > 1000 || *output < 0 || *output > 300)
        return result->Error("range");
      if (!installed) {
        auto* plugin = FlutterWebRTCPluginSharedInstance();
        if (!plugin) return result->Error("plugin");
        auto processing = plugin->audio_processing();
        if (!processing.get()) return result->Error("unavailable");
        processing->SetCapturePostProcessing(&capture);
        // Never register a channel-0-only processor on stereo playback.
        // Receive meters observe the decoded tracks without touching playout.
        installed = true;
      }
      capture.stage.Set(*input);
      result->Success();
    } else if (call.method_name() == "defaultOutput") {
      result->Success(EncodableValue(vox::DefaultOutput()));
    } else if (call.method_name() == "outputStatus") {
      const auto* id = std::get_if<std::string>(call.arguments());
      if (!id) return result->Error("args");
      result->Success(EncodableValue(vox::CheckOutput(*id)));
    } else if (call.method_name() == "levels") {
      result->Success(EncodableValue(EncodableList{
          EncodableValue(capture.stage.Read()), EncodableValue(VoiceLevel::ReadReceivePeak())}));
    } else {
      result->NotImplemented();
    }
  });
}
