#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace board {
std::vector<std::pair<std::string, std::string>> Sources();
bool Start(const std::string& token, bool sample);
void Stop();
std::vector<uint8_t> Take();
void Volume(int percent);
void Play(const std::vector<uint8_t>& pcm);
void Mix(float* data, int frames);
std::vector<int> Status();
}
