#include "audio_board.h"
#include <windows.h>
#include <audioclient.h>
#include <audioclientactivationparams.h>
#include <mmdeviceapi.h>
#include <wrl.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <mutex>
#include <thread>

namespace board {
namespace {
using namespace Microsoft::WRL;
constexpr size_t limit = 48000 * 15;
enum Mode { failed = -1, idle, starting, sharing, recording, ready };
std::atomic<int> state{idle}, volume{35}, peak{0};
std::atomic<bool> playing{false}, packets{false};
std::mutex guard;
std::array<short, 4800> ring{};
size_t readAt = 0, queued = 0, offset = 0;
std::vector<short> sample, clip;
std::thread worker;
HANDLE cancel = nullptr;

struct Target {
  DWORD pid = 0;
  HANDLE process = nullptr;
  std::string token;
  std::string label;
  explicit Target(HWND window) {
    if (!IsWindowVisible(window) || GetWindow(window, GW_OWNER) ||
        window == GetShellWindow()) return;
    GetWindowThreadProcessId(window, &pid);
    if (!pid || pid == GetCurrentProcessId()) return;
    process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | SYNCHRONIZE, FALSE, pid);
    FILETIME born, exitTime, kernel, user;
    wchar_t path[MAX_PATH];
    DWORD n = MAX_PATH;
    if (!process || !GetProcessTimes(process, &born, &exitTime, &kernel, &user) ||
        !QueryFullProcessImageNameW(process, 0, path, &n)) return;
    const auto* base = wcsrchr(path, L'\\');
    base = base ? base + 1 : path;
    if (!_wcsicmp(base,L"explorer.exe") || !_wcsicmp(base,L"voxtower.exe")) return;
    char name[MAX_PATH * 4];
    if (!WideCharToMultiByte(CP_UTF8, 0, base, -1, name, sizeof(name), nullptr, nullptr)) return;
    label = std::string(name) +  "  /  " + std::to_string(pid);
    token = std::to_string(pid) + "-" + std::to_string(born.dwHighDateTime) +
            "-" + std::to_string(born.dwLowDateTime);
  }
  ~Target() { if (process) CloseHandle(process); }
};

class Activation final : public RuntimeClass<RuntimeClassFlags<ClassicCom>,
    IActivateAudioInterfaceCompletionHandler, FtmBase> {
 public:
  HANDLE done = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  ComPtr<IAudioClient> client;
  ~Activation() { if (done) CloseHandle(done); }
  HRESULT STDMETHODCALLTYPE ActivateCompleted(IActivateAudioInterfaceAsyncOperation* op) override {
    HRESULT hr = E_FAIL;
    ComPtr<IUnknown> result;
    if (SUCCEEDED(op->GetActivateResult(&hr, &result)) && SUCCEEDED(hr) && result)
      result.As(&client);
    SetEvent(done);
    return S_OK;
  }
};

// Worker owns COM objects. Never open an endpoint loopback as a fallback.
bool Run(HANDLE process, DWORD pid, bool save) {
  auto completion = Make<Activation>();
  if (!completion || !completion->done) return false;
  AUDIOCLIENT_ACTIVATION_PARAMS args{};
  args.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
  args.ProcessLoopbackParams = {pid, PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE};
  PROPVARIANT prop{};
  prop.vt = VT_BLOB;
  prop.blob = {sizeof(args), reinterpret_cast<BYTE*>(&args)};
  ComPtr<IActivateAudioInterfaceAsyncOperation> op;
  if (FAILED(ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK,
        __uuidof(IAudioClient), &prop, completion.Get(), &op))) return false;
  HANDLE waits[] = {cancel, process, completion->done};
  if (WaitForMultipleObjects(3, waits, FALSE, 5000) != WAIT_OBJECT_0 + 2) return false;
  struct SampleEvent {
    HANDLE value = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    ~SampleEvent(){ if(value) CloseHandle(value); }
  } event;
  if(!event.value) return false;
  waits[2] = event.value;
  auto client = completion->client;
  WAVEFORMATEX format{WAVE_FORMAT_PCM, 2, 48000, 192000, 4, 16, 0};
  ComPtr<IAudioCaptureClient> stream;
  if (!client || FAILED(client->Initialize(AUDCLNT_SHAREMODE_SHARED,
        AUDCLNT_STREAMFLAGS_LOOPBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM |
        AUDCLNT_STREAMFLAGS_EVENTCALLBACK, 0, 0, &format, nullptr)) ||
      FAILED(client->GetService(IID_PPV_ARGS(&stream))) || FAILED(client->SetEventHandle(event.value)) || FAILED(client->Start())) return false;
  state = save ? recording : sharing;
  const auto start = GetTickCount64();
  bool drain = false;
  for (;;) {
    const DWORD result = WaitForMultipleObjects(3, waits, FALSE, drain ? 0 : 250);
    if (result != WAIT_OBJECT_0 + 2 && result != WAIT_TIMEOUT) break;
    if (save && GetTickCount64() - start >= 15000) break;
    UINT32 frames = 0;
    if (FAILED(stream->GetNextPacketSize(&frames))) return false;
    drain = frames != 0;
    if (!frames) continue;
    packets = true;
    BYTE* bytes = nullptr;
    DWORD flags = 0;
    if (FAILED(stream->GetBuffer(&bytes, &frames, &flags, nullptr, nullptr))) return false;
    const auto* pcm = reinterpret_cast<const short*>(bytes);
    int top = 0;
    bool full = false;
    {
      std::lock_guard<std::mutex> lock(guard);
      for (UINT32 i = 0; i < frames; ++i) {
        const short v = !pcm || (flags & AUDCLNT_BUFFERFLAGS_SILENT)
          ? 0 : static_cast<short>((pcm[2*i] + pcm[2*i+1]) / 2);
        top = (std::max)(top, std::abs(static_cast<int>(v)));
        if (save) {
          sample.push_back(v);
          if (sample.size() >= limit) { full = true; break; }
        } else {
          ring[(readAt + queued) % ring.size()] = v;
          if (queued < ring.size()) ++queued;
          else readAt = (readAt + 1) % ring.size();
        }
      }
    }
    if (top > peak.load()) peak = top;
    if (FAILED(stream->ReleaseBuffer(frames))) return false;
    if (full) break;
  }
  client->Stop();
  return save && WaitForSingleObject(process, 0) == WAIT_TIMEOUT;
}

void Finish() {
  if (cancel) SetEvent(cancel);
  if (worker.joinable()) worker.join();
  if (cancel) CloseHandle(cancel);
  cancel = nullptr;
  state = idle;
  peak = 0;
  packets = false;
}
}  // namespace

std::vector<std::pair<std::string, std::string>> Sources() {
  using List = std::vector<std::pair<std::string, std::string>>;
  List list;
  EnumWindows([](HWND hwnd, LPARAM context) -> BOOL {
    auto& out = *reinterpret_cast<List*>(context);
    Target t(hwnd);
    if (!t.token.empty()) out.emplace_back(t.token, t.label);
    return TRUE;
  }, reinterpret_cast<LPARAM>(&list));
  return list;
}

void Stop() {
  playing = false;
  Finish();
  std::lock_guard<std::mutex> lock(guard);
  queued = 0;
  std::vector<short>().swap(clip);
  std::vector<short>().swap(sample);
}

bool Start(const std::string& token, bool save) {
  Stop();
  if (token.empty()) return false;
  struct Lookup { const std::string& id; HANDLE process; DWORD pid; } lookup{token,nullptr,0};
  EnumWindows([](HWND hwnd, LPARAM context) -> BOOL {
    auto& out = *reinterpret_cast<Lookup*>(context);
    Target t(hwnd);
    if (t.token != out.id) return TRUE;
    out.process = t.process;
    t.process = nullptr;
    out.pid = t.pid;
    return FALSE;
  }, reinterpret_cast<LPARAM>(&lookup));
  if (!lookup.process) return false;
  cancel = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  if (!cancel) { CloseHandle(lookup.process); return false; }
  if (save) sample.reserve(limit);
  state = starting;
  worker = std::thread([process=lookup.process, pid=lookup.pid, save]() {
    if (SUCCEEDED(CoInitializeEx(nullptr, COINIT_MULTITHREADED))) {
      state = Run(process, pid, save) ? ready : failed;
      CoUninitialize();
    } else state = failed;
    CloseHandle(process);
  });
  return true;
}

std::vector<uint8_t> Take() {
  Finish();
  std::lock_guard<std::mutex> lock(guard);
  std::vector<uint8_t> result(sample.size()*2);
  if (!sample.empty()) memcpy(result.data(), sample.data(), result.size());
  std::vector<short>().swap(sample);
  return result;
}

void Volume(int percent) { volume = percent; }
void Play(const std::vector<uint8_t>& pcm) {
  Stop();
  std::lock_guard<std::mutex> lock(guard);
  clip.resize(pcm.size()/2);
  memcpy(clip.data(), pcm.data(), pcm.size());
  offset = 0;
  playing = true;
}

// WebRTC supplies one 10 ms FloatS16 block. Skip a contested block rather
// than ever waiting in WebRTC's callback or replaying an old audio buffer.
void Mix(float* data, int frames) {
  if ((!playing && state != sharing) || !data || frames <= 0 || frames > 960) return;
  std::unique_lock<std::mutex> lock(guard, std::try_to_lock);
  if (!lock) return;
  const bool pad = playing;
  if (!pad && (state != sharing || queued < 480)) return;
  const float scale = volume.load() * .01f;
  for (int i = 0; i < frames; ++i) {
    const size_t k = static_cast<size_t>(i * 480 / frames);
    if (pad && offset + k >= clip.size()) break;
    float x = data[i] + scale * (pad ? clip[offset+k] : ring[(readAt+k)%ring.size()]);
    data[i] = (std::clamp)(x, -32768.f, 32767.f);
  }
  if (pad) {
    offset += 480;
    if (offset >= clip.size()) playing = false;
  } else {
    readAt = (readAt + 480) % ring.size();
    queued -= 480;
  }
}

std::vector<int> Status() {
  std::lock_guard<std::mutex> lock(guard);
  return {state.load(), peak.exchange(0), playing ? 1 : 0, static_cast<int>(sample.size()/48), packets ? 1 : 0};
}
}  // namespace board
