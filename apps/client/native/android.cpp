#include <jni.h>
#include "noise.h"
static VoiceFilter filter;
extern "C" JNIEXPORT void JNICALL Java_dev_voxtower_voxtower_Stage_configure(JNIEnv*,jobject,jint mode){filter.Set(mode);}
extern "C" JNIEXPORT jint JNICALL Java_dev_voxtower_voxtower_Stage_status(JNIEnv*,jobject){return filter.Status();}
extern "C" JNIEXPORT jint JNICALL Java_dev_voxtower_voxtower_Stage_cost(JNIEnv*,jobject){return filter.Cost();}
extern "C" JNIEXPORT void JNICALL Java_dev_voxtower_voxtower_Stage_filter(JNIEnv* env,jobject,jobject buffer,jint n){
  auto* samples=static_cast<float*>(env->GetDirectBufferAddress(buffer));
  if(samples && n>0 && env->GetDirectBufferCapacity(buffer)>=n*4)filter.Process(samples,n);
}
