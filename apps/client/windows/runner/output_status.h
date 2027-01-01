#pragma once

#include <audiopolicy.h>
#include <endpointvolume.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

// Read only. Do not unmute the OS, modify other apps or change global defaults.
namespace vox {
using Microsoft::WRL::ComPtr;
// Inspect only stereo pairs. Do not infer left/right from a multichannel layout.
inline const char* SilentSide(float left, float right) {
  if (left <= 0.0001f && right > 0.0001f) return "left";
  if (right <= 0.0001f && left > 0.0001f) return "right";
  return nullptr;
}
inline std::string EndpointId(IMMDevice* device) {
  LPWSTR id = nullptr;
  if (FAILED(device->GetId(&id))) return {};
  const int bytes = WideCharToMultiByte(CP_UTF8, 0, id, -1, nullptr, 0, nullptr, nullptr);
  std::string value(bytes, '\0');
  if (bytes > 0) {
    WideCharToMultiByte(CP_UTF8, 0, id, -1, value.data(), bytes, nullptr, nullptr);
    value.pop_back();
  }
  CoTaskMemFree(id);
  return value;
}

inline std::string DefaultOutput() {
  ComPtr<IMMDeviceEnumerator> devices;
  ComPtr<IMMDevice> device;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                              IID_PPV_ARGS(&devices))) ||
      FAILED(devices->GetDefaultAudioEndpoint(eRender, eMultimedia, &device))) return {};
  return EndpointId(device.Get());
}

inline std::string CheckOutput(const std::string& selected) {
  ComPtr<IMMDeviceEnumerator> devices;
  ComPtr<IMMDeviceCollection> outputs;
  UINT count = 0;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                              IID_PPV_ARGS(&devices))) ||
      FAILED(devices->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE, &outputs)) ||
      FAILED(outputs->GetCount(&count))) return "unknown";
  for (UINT i = 0; i < count; ++i) {
    ComPtr<IMMDevice> device;
    ComPtr<IAudioSessionManager2> manager;
    ComPtr<IAudioSessionEnumerator> sessions;
    int n = 0;
    if (FAILED(outputs->Item(i, &device)) ||
        FAILED(device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, nullptr,
                                reinterpret_cast<void**>(manager.GetAddressOf()))) ||
        FAILED(manager->GetSessionEnumerator(&sessions)) || FAILED(sessions->GetCount(&n))) continue;
    for (int j = 0; j < n; ++j) {
      ComPtr<IAudioSessionControl> session;
      ComPtr<IAudioSessionControl2> details;
      AudioSessionState state;
      DWORD pid = 0;
      if (FAILED(sessions->GetSession(j, &session)) ||
          FAILED(session->GetState(&state)) || state != AudioSessionStateActive ||
          FAILED(session.As(&details)) || FAILED(details->GetProcessId(&pid)) ||
          pid != GetCurrentProcessId()) continue;
      BOOL mute = FALSE;
      float gain = 1;
      ComPtr<ISimpleAudioVolume> app;
      if (SUCCEEDED(session.As(&app)) &&
          ((SUCCEEDED(app->GetMute(&mute)) && mute) ||
           (SUCCEEDED(app->GetMasterVolume(&gain)) && gain <= 0.0001f))) return "appMuted";
      ComPtr<IAudioEndpointVolume> endpoint;
      if (SUCCEEDED(device->Activate(__uuidof(IAudioEndpointVolume), CLSCTX_ALL, nullptr,
                                    reinterpret_cast<void**>(endpoint.GetAddressOf()))) &&
          ((SUCCEEDED(endpoint->GetMute(&mute)) && mute) ||
           (SUCCEEDED(endpoint->GetMasterVolumeLevelScalar(&gain)) && gain <= 0.0001f))) return "deviceMuted";
      const auto id = EndpointId(device.Get());
      if (!selected.empty() && selected.front() == '{' && !id.empty() &&
          _stricmp(selected.c_str(), id.c_str()) != 0) return "mismatch";
      UINT32 channels = 0;
      float left = 0, right = 0;
      ComPtr<IChannelAudioVolume> balance;
      if (SUCCEEDED(session.As(&balance)) &&
          SUCCEEDED(balance->GetChannelCount(&channels)) && channels == 2 &&
          SUCCEEDED(balance->GetChannelVolume(0, &left)) &&
          SUCCEEDED(balance->GetChannelVolume(1, &right))) {
        if (auto side = SilentSide(left, right)) return std::string("app-") + side;
      }
      if (endpoint && SUCCEEDED(endpoint->GetChannelCount(&channels)) && channels == 2 &&
          SUCCEEDED(endpoint->GetChannelVolumeLevelScalar(0, &left)) &&
          SUCCEEDED(endpoint->GetChannelVolumeLevelScalar(1, &right))) {
        if (auto side = SilentSide(left, right)) return std::string("device-") + side;
      }
      return "playing";
    }
  }
  return "inactive";
}
}  // namespace vox
