#include "listen_asr.h"

#include <cstdlib>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

namespace {

void print_usage() {
  std::cout
    << "listen-asr-cli\n"
    << "  transcribe --model <path> --audio <path> [--source mic|system] [--language en] [--chunk-ms 30000] [--overlap-ms 1500]\n"
    << "  benchmark --model <path> --audio <path> [--source mic|system] [--language en]\n";
}

const char *value_for_flag(const std::vector<std::string> &args, const std::string &flag) {
  for (size_t index = 0; index + 1 < args.size(); ++index) {
    if (args[index] == flag) {
      return args[index + 1].c_str();
    }
  }
  return nullptr;
}

int int_for_flag(const std::vector<std::string> &args, const std::string &flag, int fallback) {
  const char *value = value_for_flag(args, flag);
  return value != nullptr ? std::atoi(value) : fallback;
}

}  // namespace

int main(int argc, char **argv) {
  if (argc < 2) {
    print_usage();
    return 1;
  }

  std::vector<std::string> args(argv + 1, argv + argc);
  const std::string command = args.front();
  if (command != "transcribe" && command != "benchmark") {
    print_usage();
    return 1;
  }

  const char *model_path = value_for_flag(args, "--model");
  const char *audio_path = value_for_flag(args, "--audio");

  if (model_path == nullptr || audio_path == nullptr) {
    print_usage();
    return 1;
  }

  auto model_config = listen_asr_default_model_config();
  auto chunk_config = listen_asr_default_chunking_config();

  if (const char *language = value_for_flag(args, "--language")) {
    model_config.language = language;
    chunk_config.language = language;
  }
  if (const char *source = value_for_flag(args, "--source")) {
    chunk_config.source_kind = source;
  }
  model_config.n_threads = int_for_flag(args, "--threads", model_config.n_threads);
  chunk_config.chunk_ms = int_for_flag(args, "--chunk-ms", chunk_config.chunk_ms);
  chunk_config.overlap_ms = int_for_flag(args, "--overlap-ms", chunk_config.overlap_ms);
  chunk_config.beam_size = int_for_flag(args, "--beam-size", chunk_config.beam_size);

  listen_asr_handle *handle = nullptr;
  char *error_message = nullptr;
  if (listen_asr_load_model(model_path, &model_config, &handle, &error_message) != 0) {
    std::cerr << (error_message != nullptr ? error_message : "Unknown model load error.") << "\n";
    listen_asr_free_string(error_message);
    return 1;
  }

  char *json_output = nullptr;
  listen_asr_benchmark_result benchmark{};
  const int status = listen_asr_transcribe_file(
    handle,
    audio_path,
    &chunk_config,
    &json_output,
    &benchmark,
    &error_message
  );

  if (status != 0) {
    std::cerr << (error_message != nullptr ? error_message : "Unknown transcription error.") << "\n";
    listen_asr_free_string(error_message);
    listen_asr_free_handle(handle);
    return status;
  }

  if (command == "benchmark") {
    std::cout
      << "{"
      << "\"audioDurationMs\":" << benchmark.audio_duration_ms << ","
      << "\"wallTimeMs\":" << benchmark.wall_time_ms << ","
      << "\"peakRssBytes\":" << benchmark.peak_rss_bytes << ","
      << "\"segmentCount\":" << benchmark.segment_count
      << "}\n";
  } else if (command == "transcribe") {
    std::cout << json_output << "\n";
  }

  listen_asr_free_string(json_output);
  listen_asr_free_handle(handle);
  return 0;
}
