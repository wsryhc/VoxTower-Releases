#include <stdlib.h>
#include "rnnoise.h"
// Each worklet owns one instance, initialized once and collected as a unit.
static unsigned char arena[65536] __attribute__((aligned(16)));
static size_t used;
void* malloc(size_t n){
 size_t i=used;
 used+=(n+15)&~15u;
 if(used>sizeof arena)__builtin_trap();
 return arena+i;
}
void* calloc(size_t n,size_t size){return malloc(n*size);}
void free(void* ptr){(void)ptr;}
static float audio[480];
static DenoiseState* state;
float* init(void){if(!state)state=rnnoise_create(NULL);return audio;}
void process(void){rnnoise_process_frame(state,audio,audio);}


extern void vox_reset(DenoiseState*);
void reset(void){if(state)vox_reset(state);__builtin_memset(audio,0,sizeof audio);}
