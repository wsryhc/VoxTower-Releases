// Silent by default. Opt in with --capture to open a single recording session.
// Only targets a child process created by this exact executable.
// The audio fixture is a low-level, non-musical PCM test signal.
#include "../windows/runner/audio_board.h"
#include <windows.h>
#include <mmsystem.h>
#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <vector>

int fixture(int interval) {
  HWND w = CreateWindowW(L"STATIC", L"VoxTower test source", WS_POPUP,
                         -20000,-20000,2,2,nullptr,nullptr,nullptr,nullptr);
  assert(w);
  ShowWindow(w,SW_SHOWNOACTIVATE);
  ShowWindow(w,SW_SHOWNOACTIVATE);
  HWAVEOUT out = nullptr;
  WAVEFORMATEX fmt{WAVE_FORMAT_PCM, 2, 48000, 192000, 4, 16, 0};
  assert(waveOutOpen(&out,WAVE_MAPPER,&fmt,0,0,CALLBACK_NULL) == 0);
  std::array<short,96000> sound{};
  for(size_t i=0;i<sound.size();++i)
    sound[i]=static_cast<short>(160*std::sin(6.283185307179586*(i/2)/interval));
  WAVEHDR header{};
  header.lpData=reinterpret_cast<char*>(sound.data());
  header.dwBufferLength=sizeof(sound);
  header.dwFlags=WHDR_BEGINLOOP|WHDR_ENDLOOP;
  header.dwLoops=15;
  assert(!waveOutPrepareHeader(out,&header,sizeof(header)));
  assert(!waveOutWrite(out,&header,sizeof(header)));
  const auto until=GetTickCount64()+15000;
  while(GetTickCount64()<until){
    MSG msg;
    while(PeekMessage(&msg,nullptr,0,0,PM_REMOVE)){
      if (msg.message==WM_CLOSE) return 0;
      DispatchMessage(&msg);
    }
    Sleep(10);
  }
  return 0;
}
struct Child {
  PROCESS_INFORMATION proc{};
  explicit Child(int interval) {
    wchar_t path[MAX_PATH]{};
    GetModuleFileNameW(nullptr,path,MAX_PATH);
    auto cmd = L"\"" + std::wstring(path) + L"\" " + std::to_wstring(interval);
    STARTUPINFOW si{sizeof(si)};
    assert(CreateProcessW(path,cmd.data(),nullptr,nullptr,FALSE,0,nullptr,nullptr,&si,&proc));
  }
  void close(){
    PostThreadMessage(proc.dwThreadId, WM_CLOSE, 0,0);
    WaitForSingleObject(proc.hProcess,2000);
  }
  ~Child(){close();CloseHandle(proc.hThread);CloseHandle(proc.hProcess);}
};
double energy(const std::vector<uint8_t>& bytes,int period) {
  const short* p=reinterpret_cast<const short*>(bytes.data());
  double x=0,y=0;
  for(size_t i=0;i<bytes.size()/2;i++){
    x+=p[i]*std::sin(6.283185307179586*i/period);
    y+=p[i]*std::cos(6.283185307179586*i/period);
  }
  return std::hypot(x,y)*4/bytes.size();
}
int main(int argc,char** argv){
  if(argc==2 && (!strcmp(argv[1],"96") || !strcmp(argv[1],"48")))
    return fixture(atoi(argv[1]));
  std::array<float,480> frame{};
  std::vector<short> clip(960,1000);
  std::vector<uint8_t> bytes(clip.size()*2);
  memcpy(bytes.data(),clip.data(),bytes.size());
  board::Volume(50);
  board::Play(bytes);
  board::Mix(frame.data(),480);
  assert(frame[0]==500 && board::Status()[2]);
  frame.fill(32700);
  board::Mix(frame.data(),480);
  assert(frame[0]==32767 && !board::Status()[2]);
  board::Stop();
  if(argc!=2 || strcmp(argv[1],"--capture")!=0){
    puts("OK clip volume, limiter and stop (silent)");
    return 0;
  }
  assert(!board::Start("obsolete",false));
  Child a(96),b(48);
  Sleep(700);
  std::string id;
  for(auto& item:board::Sources()){
    if(item.first.find(std::to_string(a.proc.dwProcessId)+"-")==0)id=item.first;
  }
  if(id.empty()){puts("Fixture window missing");return 2;}
  if(!board::Start(id,true))return 3;
  for(int attempt=0;attempt<50 && board::Status()[3]<1000;++attempt) Sleep(200);
  frame.fill(0);
  board::Mix(frame.data(),480);
  assert(frame[0]==0);
  auto status=board::Status();
  auto data=board::Take();
  printf("Mode %d, %zu bytes\n",status[0],data.size());
  if(data.empty())return 4;
  double target=energy(data,96), other=energy(data,48);
  printf("Selected amplitude %.2f, unrelated amplitude %.2f\n",target,other);
  if(target<1 || other>target*.10)return 5;
  board::Play(data);
  bool ok=false;
  for(size_t i=0;i<data.size()/960;i++){
    frame.fill(0);
    board::Mix(frame.data(),480);
    if(*std::max_element(frame.begin(),frame.end())>1){ok=true;break;}
  }
  board::Stop();
  if(!ok)return 7;
  puts("OK clip volume, limiter, isolated recording and recorded clip mixing");
}
