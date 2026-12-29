#include <cmath>
#include <cstdio>
#include <initializer_list>
#include "gain_stage.h"

int main() {
  GainStage send(true), receive(false);
  float samples[] = {0, 250, -250, 200, -200};
  if (send.Read() != -1) return 1;
  send.Process(samples, 5);
  if (samples[1] != 250 || samples[2] != -250 || send.Read() != 250.0/32768) return 2;
  send.Set(400);
  send.Process(samples, 5);
  if (samples[0] != 0 || samples[1] != 1000 || samples[2] != -1000 ||
      send.Read() != 1000.0/32768) return 3;
  receive.Set(300);
  receive.Process(samples, 5);
  if (receive.Read() != 1000.0/32768 || samples[1] != 3000) return 4;
  send.Set(1000);
  float loud[] = {32000, -32000};
  send.Process(loud, 2);
  if (loud[0] >= 32768 || loud[0] < 26214 || loud[0] != -loud[1]) return 5;
  send.Set(0);
  send.Process(loud, 2);
  if (loud[0] != 0 || loud[1] != 0) return 6;
  send.Set(100);
  send.SetThreshold(-46);
  send.EnableGate(true);
  float block[160]{};
  block[3]=20000;
  send.Process(block,160);
  if(block[3]!=0) return 7;
  for(int k=0;k<4;++k){
    for(int i=0;i<160;++i)block[i]=(i%40<20)?400.f:-400.f;
    send.Process(block,160);
    if(k<2 && block[43]!=0)return 8;
  }
  if(block[43]!=400.f)return 9;
  for(int k=0;k<30;++k){
    for(auto& x:block)x=40;
    send.Process(block,160);
  }
  if(block[43]!=0)return 10;
  GainStage background(true), visible(true);
  for (int gain : {0, 50, 100, 300}) {
    background.Set(gain);
    visible.Set(gain);
    for (int k = 0; k < 35; ++k) {
      background.EnableGate(k >= 2 && k < 32);
      visible.EnableGate(k >= 2 && k < 32);
      float a[160], b[160];
      for (int i=0; i<160; ++i)
        a[i]=b[i]=(i%40<20 ? 1.f : -1.f)*(k<9 ? 12000.f : 5.f);
      background.Process(a,160,false);
      visible.Process(b,160);
      for (int i=0; i<160; ++i) if (a[i]!=b[i]) return 11;
      if (background.Read()!=-1) return 12;
    }
  }
  puts("PASS: identical background audio, no peak metering");
  puts("PASS: impulse rejection, sustained activity, hangover and closure");
  puts("PASS: unity, 4x capture, 3x receive, peak meters, overload, silence");
  return 0;
}
