#include "noise.h"
#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
static PROCESS_MEMORY_COUNTERS_EX usage(){
 PROCESS_MEMORY_COUNTERS_EX u{};
 GetProcessMemoryInfo(GetCurrentProcess(),reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&u),sizeof(u));
 return u;
}
#endif
#include <cstdio>
#include <initializer_list>
#include <cstdlib>
int main(){
 VoiceFilter v;
#ifdef _WIN32
 const auto base=usage();
#endif
 for(int n:{480,320,160}){
  float data[480]; double before=0,after=0;
  v.Set(2);
  auto start=std::chrono::steady_clock::now();
  for(int j=0;j<1000;++j){
   for(int i=0;i<n;++i){
    data[i]=float(rand()%2001-1000);
    if(j>500)before+=data[i]*data[i];
   }
   v.Process(data,n);
   for(int i=0;i<n;i++){
    if(!std::isfinite(data[i]))return 1;
    if(j>500)after+=data[i]*data[i];
   }
  }
  auto t=std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count();
  printf("%d samples: %.3f ms/frame including input generation, %.2f%% of one core, synthetic noise %.1f dB, state %d bytes\n",n,t,10*t,10*log10(after/before),rnnoise_get_size());
#ifdef _WIN32
  if (n==480) {
    auto m=usage();
    printf("standalone delta: private commit %lld KiB, total working set %lld KiB\n",
        (static_cast<long long>(m.PrivateUsage)-base.PrivateUsage)/1024,
        (static_cast<long long>(m.WorkingSetSize)-base.WorkingSetSize)/1024);
  }
#endif
  if(after>=before || v.Status()!=1)return 2;
  v.Set(0);data[0]=12.f;v.Process(data,n);if(data[0]!=12.f)return 3;
 }
 return 0;
}
