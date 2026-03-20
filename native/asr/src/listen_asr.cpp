#include "listen_asr.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cctype>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <limits>
#include <memory>
#include <mutex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "whisper.h"

#if defined(__APPLE__)
#include <mach/mach.h>
#elif defined(__linux__)
#include <sys/resource.h>
#endif

struct listen_asr_handle {
  whisper_context *context = nullptr;
  listen_asr_model_config config{};
  std::string model_path;
  std::atomic<bool> cancelled = false;
  std::mutex mutex;
};

namespace {

constexpr int kExpectedSampleRate = 16000;
constexpr int kDefaultChunkMs = 30000;
constexpr int kDefaultOverlapMs = 1500;

struct WavFileReader {
  std::ifstream input;
  int sample_rate = 0;
  int channels = 0;
  uint16_t audio_format = 0;
  uint16_t bits_per_sample = 0;
  uint64_t data_offset = 0;
  uint64_t data_bytes = 0;

  size_t bytes_per_sample() const {
    return static_cast<size_t>(bits_per_sample / 8u);
  }

  size_t bytes_per_frame() const {
    return static_cast<size_t>(channels) * bytes_per_sample();
  }

  size_t total_frames() const {
    const auto frame_bytes = bytes_per_frame();
    return frame_bytes == 0 ? 0 : static_cast<size_t>(data_bytes / frame_bytes);
  }

  std::vector<float> read_mono_chunk(size_t start_frame, size_t frame_count) {
    const auto frames_available = total_frames();
    if (start_frame >= frames_available || frame_count == 0) {
      return {};
    }

    const size_t frames_to_read = std::min(frame_count, frames_available - start_frame);
    const size_t sample_count = frames_to_read * static_cast<size_t>(channels);
    std::vector<float> mono_pcm;
    mono_pcm.reserve(frames_to_read);

    input.clear();
    input.seekg(
      static_cast<std::streamoff>(data_offset + static_cast<uint64_t>(start_frame * bytes_per_frame())),
      std::ios::beg
    );
    if (!input) {
      throw std::runtime_error("Failed to seek to WAV audio data.");
    }

    if (audio_format == 1 && bits_per_sample == 16) {
      std::vector<int16_t> samples(sample_count);
      input.read(reinterpret_cast<char *>(samples.data()), static_cast<std::streamsize>(sample_count * sizeof(int16_t)));
      if (static_cast<size_t>(input.gcount()) != sample_count * sizeof(int16_t)) {
        throw std::runtime_error("Unexpected EOF while reading PCM16 WAV audio.");
      }

      for (size_t index = 0; index + channels <= samples.size(); index += static_cast<size_t>(channels)) {
        float mixed = 0.0f;
        for (int channel = 0; channel < channels; ++channel) {
          mixed += static_cast<float>(samples[index + static_cast<size_t>(channel)]) / 32768.0f;
        }
        mono_pcm.push_back(mixed / static_cast<float>(channels));
      }
      return mono_pcm;
    }

    if (audio_format == 3 && bits_per_sample == 32) {
      std::vector<float> samples(sample_count);
      input.read(reinterpret_cast<char *>(samples.data()), static_cast<std::streamsize>(sample_count * sizeof(float)));
      if (static_cast<size_t>(input.gcount()) != sample_count * sizeof(float)) {
        throw std::runtime_error("Unexpected EOF while reading float32 WAV audio.");
      }

      for (size_t index = 0; index + channels <= samples.size(); index += static_cast<size_t>(channels)) {
        float mixed = 0.0f;
        for (int channel = 0; channel < channels; ++channel) {
          mixed += samples[index + static_cast<size_t>(channel)];
        }
        mono_pcm.push_back(mixed / static_cast<float>(channels));
      }
      return mono_pcm;
    }

    throw std::runtime_error("Unsupported WAV encoding. Use PCM16 or float32 mono/stereo WAV.");
  }
};

struct Segment {
  std::string source;
  int64_t start_ms = 0;
  int64_t end_ms = 0;
  std::string text;
  float confidence = -1.0f;
};

uint32_t read_u32(std::istream &input) {
  uint8_t bytes[4];
  input.read(reinterpret_cast<char *>(bytes), 4);
  if (!input) {
    throw std::runtime_error("Unexpected EOF while reading WAV header.");
  }
  return static_cast<uint32_t>(bytes[0]) |
         (static_cast<uint32_t>(bytes[1]) << 8u) |
         (static_cast<uint32_t>(bytes[2]) << 16u) |
         (static_cast<uint32_t>(bytes[3]) << 24u);
}

uint16_t read_u16(std::istream &input) {
  uint8_t bytes[2];
  input.read(reinterpret_cast<char *>(bytes), 2);
  if (!input) {
    throw std::runtime_error("Unexpected EOF while reading WAV header.");
  }
  return static_cast<uint16_t>(bytes[0]) |
         (static_cast<uint16_t>(bytes[1]) << 8u);
}

std::string trim(std::string value) {
  auto not_space = [](unsigned char character) { return !std::isspace(character); };
  value.erase(value.begin(), std::find_if(value.begin(), value.end(), not_space));
  value.erase(std::find_if(value.rbegin(), value.rend(), not_space).base(), value.end());
  return value;
}

std::string normalize_text(const std::string &value) {
  std::ostringstream output;
  bool last_was_space = false;
  for (unsigned char character : value) {
    if (std::isspace(character)) {
      if (!last_was_space) {
        output << ' ';
      }
      last_was_space = true;
    } else {
      output << static_cast<char>(std::tolower(character));
      last_was_space = false;
    }
  }
  return trim(output.str());
}

std::string json_escape(std::string_view value) {
  std::ostringstream output;
  for (unsigned char character : value) {
    switch (character) {
      case '\\': output << "\\\\"; break;
      case '"': output << "\\\""; break;
      case '\b': output << "\\b"; break;
      case '\f': output << "\\f"; break;
      case '\n': output << "\\n"; break;
      case '\r': output << "\\r"; break;
      case '\t': output << "\\t"; break;
      default:
        if (character < 0x20) {
          output << "\\u" << std::hex << std::setw(4) << std::setfill('0') << static_cast<int>(character);
        } else {
          output << static_cast<char>(character);
        }
    }
  }
  return output.str();
}

std::string build_json_output(
  const std::string &audio_path,
  const std::string &model_path,
  const std::vector<Segment> &segments,
  const listen_asr_benchmark_result &benchmark
) {
  std::ostringstream output;
  output << "{";
  output << "\"audioPath\":\"" << json_escape(audio_path) << "\",";
  output << "\"modelPath\":\"" << json_escape(model_path) << "\",";
  output << "\"audioDurationMs\":" << benchmark.audio_duration_ms << ",";
  output << "\"wallTimeMs\":" << benchmark.wall_time_ms << ",";
  output << "\"peakRssBytes\":" << benchmark.peak_rss_bytes << ",";
  output << "\"segmentCount\":" << benchmark.segment_count << ",";
  output << "\"segments\":[";
  for (size_t index = 0; index < segments.size(); ++index) {
    const auto &segment = segments[index];
    if (index > 0) {
      output << ",";
    }
    output << "{";
    output << "\"source\":\"" << json_escape(segment.source) << "\",";
    output << "\"startMs\":" << segment.start_ms << ",";
    output << "\"endMs\":" << segment.end_ms << ",";
    output << "\"text\":\"" << json_escape(segment.text) << "\"";
    if (segment.confidence >= 0.0f) {
      output << ",\"confidence\":" << std::fixed << std::setprecision(4) << segment.confidence;
    }
    output << "}";
  }
  output << "]}";
  return output.str();
}

char *copy_c_string(const std::string &value) {
  auto *buffer = new char[value.size() + 1];
  std::memcpy(buffer, value.c_str(), value.size() + 1);
  return buffer;
}

void set_error(char **error_message, const std::string &message) {
  if (error_message != nullptr) {
    *error_message = copy_c_string(message);
  }
}

uint64_t current_rss_bytes() {
#if defined(__APPLE__)
  mach_task_basic_info info{};
  mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
  if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, reinterpret_cast<task_info_t>(&info), &count) == KERN_SUCCESS) {
    return static_cast<uint64_t>(info.resident_size);
  }
  return 0;
#elif defined(__linux__)
  struct rusage usage {};
  if (getrusage(RUSAGE_SELF, &usage) == 0) {
    return static_cast<uint64_t>(usage.ru_maxrss) * 1024u;
  }
  return 0;
#else
  return 0;
#endif
}

WavFileReader open_wav_file(const std::string &path) {
  WavFileReader reader;
  reader.input = std::ifstream(path, std::ios::binary);
  if (!reader.input) {
    throw std::runtime_error("Unable to open WAV file: " + path);
  }

  char riff[4];
  reader.input.read(riff, 4);
  if (std::strncmp(riff, "RIFF", 4) != 0) {
    throw std::runtime_error("WAV file is missing RIFF header.");
  }

  (void) read_u32(reader.input);

  char wave[4];
  reader.input.read(wave, 4);
  if (std::strncmp(wave, "WAVE", 4) != 0) {
    throw std::runtime_error("WAV file is missing WAVE signature.");
  }

  while (reader.input) {
    char chunk_id[4];
    reader.input.read(chunk_id, 4);
    if (!reader.input) {
      break;
    }
    const auto chunk_size = read_u32(reader.input);
    const auto chunk_start = reader.input.tellg();

    if (std::strncmp(chunk_id, "fmt ", 4) == 0) {
      reader.audio_format = read_u16(reader.input);
      reader.channels = static_cast<int>(read_u16(reader.input));
      reader.sample_rate = static_cast<int>(read_u32(reader.input));
      (void) read_u32(reader.input);
      (void) read_u16(reader.input);
      reader.bits_per_sample = read_u16(reader.input);
    } else if (std::strncmp(chunk_id, "data", 4) == 0) {
      reader.data_offset = static_cast<uint64_t>(chunk_start);
      reader.data_bytes = chunk_size;
    }

    reader.input.seekg(chunk_start + static_cast<std::streamoff>(chunk_size));
    if (chunk_size % 2 == 1) {
      reader.input.seekg(1, std::ios::cur);
    }
  }

  if (reader.sample_rate != kExpectedSampleRate) {
    throw std::runtime_error("Expected a normalized 16 kHz WAV file.");
  }
  if (reader.channels == 0 || reader.data_bytes == 0) {
    throw std::runtime_error("WAV file does not contain audio data.");
  }
  if (!((reader.audio_format == 1 && reader.bits_per_sample == 16) || (reader.audio_format == 3 && reader.bits_per_sample == 32))) {
    throw std::runtime_error("Unsupported WAV encoding. Use PCM16 or float32 mono/stereo WAV.");
  }

  return reader;
}

float segment_confidence(whisper_context *context, int segment_index) {
  const int token_count = whisper_full_n_tokens(context, segment_index);
  if (token_count <= 0) {
    return -1.0f;
  }
  float total_probability = 0.0f;
  for (int token_index = 0; token_index < token_count; ++token_index) {
    total_probability += whisper_full_get_token_p(context, segment_index, token_index);
  }
  return total_probability / static_cast<float>(token_count);
}

int longest_word_overlap(const std::string &left, const std::string &right);

bool should_merge(const Segment &left, const Segment &right) {
  if (left.source != right.source) {
    return false;
  }
  if (right.start_ms > left.end_ms + 250) {
    return false;
  }
  const auto left_text = normalize_text(left.text);
  const auto right_text = normalize_text(right.text);
  if (left_text == right_text) {
    return true;
  }
  return longest_word_overlap(left.text, right.text) >= 2;
}

std::vector<std::string> split_words(const std::string &value) {
  std::istringstream input(normalize_text(value));
  std::vector<std::string> words;
  std::string word;
  while (input >> word) {
    words.push_back(word);
  }
  return words;
}

int longest_word_overlap(const std::string &left, const std::string &right) {
  const auto left_words = split_words(left);
  const auto right_words = split_words(right);
  const auto max_count = std::min(left_words.size(), right_words.size());

  for (size_t count = max_count; count >= 1; --count) {
    if (std::equal(left_words.end() - static_cast<long>(count), left_words.end(), right_words.begin())) {
      return static_cast<int>(count);
    }
    if (count == 1) {
      break;
    }
  }

  return 0;
}

std::string trim_word_overlap(const std::string &left, const std::string &right, int overlap_words) {
  auto right_words = split_words(right);
  if (overlap_words <= 0 || static_cast<size_t>(overlap_words) >= right_words.size()) {
    return left;
  }

  std::ostringstream output;
  output << trim(left);
  for (size_t index = static_cast<size_t>(overlap_words); index < right_words.size(); ++index) {
    output << ' ' << right_words[index];
  }
  return trim(output.str());
}

std::vector<Segment> merge_segments(std::vector<Segment> segments) {
  std::sort(segments.begin(), segments.end(), [](const Segment &left, const Segment &right) {
    if (left.start_ms != right.start_ms) {
      return left.start_ms < right.start_ms;
    }
    return left.end_ms < right.end_ms;
  });

  std::vector<Segment> merged;
  for (const auto &segment : segments) {
    if (trim(segment.text).empty()) {
      continue;
    }
    if (!merged.empty() && should_merge(merged.back(), segment)) {
      auto &previous = merged.back();
      previous.end_ms = std::max(previous.end_ms, segment.end_ms);
      const auto overlap_words = longest_word_overlap(previous.text, segment.text);
      if (overlap_words >= 2) {
        previous.text = trim_word_overlap(previous.text, segment.text, overlap_words);
      }
      if (previous.confidence < 0.0f) {
        previous.confidence = segment.confidence;
      } else if (segment.confidence >= 0.0f) {
        previous.confidence = (previous.confidence + segment.confidence) / 2.0f;
      }
      continue;
    }
    merged.push_back(segment);
  }
  return merged;
}

bool abort_callback(void *data) {
  auto *handle = static_cast<listen_asr_handle *>(data);
  return handle != nullptr && handle->cancelled.load();
}

whisper_full_params build_whisper_params(
  listen_asr_handle *handle,
  const listen_asr_chunking_config &config
) {
  whisper_full_params params = whisper_full_default_params(
    config.beam_size > 1 ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY
  );
  params.n_threads = std::max(1, handle->config.n_threads);
  params.translate = handle->config.translate;
  params.no_context = config.no_context;
  params.no_timestamps = !config.enable_timestamps;
  params.print_progress = handle->config.print_progress;
  params.print_realtime = false;
  params.print_timestamps = false;
  params.suppress_nst = handle->config.suppress_non_speech;
  params.language = (config.language != nullptr && std::strlen(config.language) > 0)
    ? config.language
    : ((handle->config.language != nullptr && std::strlen(handle->config.language) > 0) ? handle->config.language : "en");
  params.detect_language = std::strcmp(params.language, "auto") == 0;
  params.initial_prompt = handle->config.initial_prompt;
  params.audio_ctx = config.audio_ctx;
  params.n_max_text_ctx = config.max_text_context_tokens;
  params.abort_callback = abort_callback;
  params.abort_callback_user_data = handle;
  if (config.beam_size > 1) {
    params.beam_search.beam_size = config.beam_size;
  }
  if (config.enable_vad) {
    params.vad = true;
    params.vad_model_path = handle->config.vad_model_path;
  }
  return params;
}

std::vector<Segment> transcribe_wav_file(
  listen_asr_handle *handle,
  WavFileReader &reader,
  const listen_asr_chunking_config &config
) {
  if (reader.total_frames() == 0) {
    return {};
  }

  const int chunk_ms = config.chunk_ms > 0 ? config.chunk_ms : kDefaultChunkMs;
  const int overlap_ms = config.overlap_ms >= 0 ? config.overlap_ms : kDefaultOverlapMs;
  const size_t chunk_samples = static_cast<size_t>((static_cast<int64_t>(chunk_ms) * kExpectedSampleRate) / 1000);
  const size_t overlap_samples = static_cast<size_t>((static_cast<int64_t>(overlap_ms) * kExpectedSampleRate) / 1000);
  const size_t step_samples = chunk_samples > overlap_samples ? chunk_samples - overlap_samples : chunk_samples;
  const size_t total_frames = reader.total_frames();
  const auto params = build_whisper_params(handle, config);

  std::vector<Segment> segments;
  for (size_t start = 0; start < total_frames; start += std::max<size_t>(1, step_samples)) {
    if (handle->cancelled.load()) {
      throw std::runtime_error("ASR job cancelled.");
    }

    const size_t end = std::min(total_frames, start + chunk_samples);
    auto chunk = reader.read_mono_chunk(start, end - start);

    if (whisper_full(handle->context, params, chunk.data(), static_cast<int>(chunk.size())) != 0) {
      throw std::runtime_error("whisper_full() failed.");
    }

    const int count = whisper_full_n_segments(handle->context);
    for (int index = 0; index < count; ++index) {
      const auto *raw_text = whisper_full_get_segment_text(handle->context, index);
      const auto text = trim(raw_text == nullptr ? "" : raw_text);
      if (text.empty()) {
        continue;
      }
      const auto confidence = segment_confidence(handle->context, index);
      const auto start_ms = static_cast<int64_t>(start * 1000 / kExpectedSampleRate) + whisper_full_get_segment_t0(handle->context, index) * 10;
      const auto end_ms = static_cast<int64_t>(start * 1000 / kExpectedSampleRate) + whisper_full_get_segment_t1(handle->context, index) * 10;
      segments.push_back(Segment{
        config.source_kind != nullptr ? config.source_kind : "mic",
        start_ms,
        std::max(start_ms, end_ms),
        text,
        confidence
      });
    }

    if (end >= total_frames) {
      break;
    }
  }

  return merge_segments(std::move(segments));
}

}  // namespace

listen_asr_model_config listen_asr_default_model_config(void) {
  listen_asr_model_config config{};
  config.n_threads = 4;
  config.enable_gpu = true;
  config.enable_coreml = true;
  config.translate = false;
  config.print_progress = false;
  config.suppress_non_speech = true;
  config.language = "en";
  config.initial_prompt = nullptr;
  config.vad_model_path = nullptr;
  return config;
}

listen_asr_chunking_config listen_asr_default_chunking_config(void) {
  listen_asr_chunking_config config{};
  config.chunk_ms = kDefaultChunkMs;
  config.overlap_ms = kDefaultOverlapMs;
  config.beam_size = 1;
  config.audio_ctx = 0;
  config.max_text_context_tokens = 0;
  config.no_context = true;
  config.enable_timestamps = true;
  config.enable_vad = false;
  config.language = "en";
  config.source_kind = "mic";
  return config;
}

int listen_asr_load_model(
  const char *model_path,
  const listen_asr_model_config *config,
  listen_asr_handle **out_handle,
  char **error_message
) {
  if (model_path == nullptr || std::strlen(model_path) == 0) {
    set_error(error_message, "A non-empty model path is required.");
    return 1;
  }
  if (out_handle == nullptr) {
    set_error(error_message, "out_handle must not be null.");
    return 1;
  }

  try {
    auto *handle = new listen_asr_handle();
    handle->config = config != nullptr ? *config : listen_asr_default_model_config();
    handle->model_path = model_path;

    whisper_context_params params = whisper_context_default_params();
    params.use_gpu = handle->config.enable_gpu;
    handle->context = whisper_init_from_file_with_params(model_path, params);
    if (handle->context == nullptr) {
      delete handle;
      set_error(error_message, "Failed to initialize whisper model.");
      return 1;
    }

    *out_handle = handle;
    return 0;
  } catch (const std::exception &error) {
    set_error(error_message, error.what());
    return 1;
  }
}

int listen_asr_transcribe_file(
  listen_asr_handle *handle,
  const char *audio_path,
  const listen_asr_chunking_config *config,
  char **json_output,
  listen_asr_benchmark_result *benchmark_result,
  char **error_message
) {
  if (handle == nullptr || handle->context == nullptr) {
    set_error(error_message, "ASR handle is not initialized.");
    return 1;
  }
  if (audio_path == nullptr || std::strlen(audio_path) == 0) {
    set_error(error_message, "A non-empty audio path is required.");
    return 1;
  }
  if (json_output == nullptr) {
    set_error(error_message, "json_output must not be null.");
    return 1;
  }

  try {
    std::lock_guard<std::mutex> guard(handle->mutex);
    handle->cancelled.store(false);

    const auto effective_config = config != nullptr ? *config : listen_asr_default_chunking_config();
    auto wav = open_wav_file(audio_path);
    const auto started_at = std::chrono::steady_clock::now();
    auto segments = transcribe_wav_file(handle, wav, effective_config);
    const auto finished_at = std::chrono::steady_clock::now();

    listen_asr_benchmark_result result{};
    result.wall_time_ms = static_cast<int64_t>(
      std::chrono::duration_cast<std::chrono::milliseconds>(finished_at - started_at).count()
    );
    result.audio_duration_ms = static_cast<int64_t>(wav.total_frames() * 1000 / kExpectedSampleRate);
    result.peak_rss_bytes = current_rss_bytes();
    result.segment_count = static_cast<int32_t>(segments.size());

    const auto payload = build_json_output(audio_path, handle->model_path, segments, result);
    *json_output = copy_c_string(payload);

    if (benchmark_result != nullptr) {
      *benchmark_result = result;
    }
    return 0;
  } catch (const std::exception &error) {
    set_error(error_message, error.what());
    return 1;
  }
}

void listen_asr_cancel(listen_asr_handle *handle) {
  if (handle != nullptr) {
    handle->cancelled.store(true);
  }
}

void listen_asr_free_handle(listen_asr_handle *handle) {
  if (handle == nullptr) {
    return;
  }
  if (handle->context != nullptr) {
    whisper_free(handle->context);
    handle->context = nullptr;
  }
  delete handle;
}

void listen_asr_free_string(char *value) {
  delete[] value;
}
