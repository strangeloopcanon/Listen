#ifndef LISTEN_ASR_H
#define LISTEN_ASR_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct listen_asr_handle listen_asr_handle;

typedef struct listen_asr_model_config {
  int32_t n_threads;
  bool enable_gpu;
  bool enable_coreml;
  bool translate;
  bool print_progress;
  bool suppress_non_speech;
  const char *language;
  const char *initial_prompt;
  const char *vad_model_path;
} listen_asr_model_config;

typedef struct listen_asr_chunking_config {
  int32_t chunk_ms;
  int32_t overlap_ms;
  int32_t beam_size;
  int32_t audio_ctx;
  int32_t max_text_context_tokens;
  bool no_context;
  bool enable_timestamps;
  bool enable_vad;
  const char *language;
  const char *source_kind;
} listen_asr_chunking_config;

typedef struct listen_asr_benchmark_result {
  int64_t wall_time_ms;
  int64_t audio_duration_ms;
  uint64_t peak_rss_bytes;
  int32_t segment_count;
} listen_asr_benchmark_result;

listen_asr_model_config listen_asr_default_model_config(void);
listen_asr_chunking_config listen_asr_default_chunking_config(void);

int listen_asr_load_model(
  const char *model_path,
  const listen_asr_model_config *config,
  listen_asr_handle **out_handle,
  char **error_message
);

int listen_asr_transcribe_file(
  listen_asr_handle *handle,
  const char *audio_path,
  const listen_asr_chunking_config *config,
  char **json_output,
  listen_asr_benchmark_result *benchmark_result,
  char **error_message
);

void listen_asr_cancel(listen_asr_handle *handle);
void listen_asr_free_handle(listen_asr_handle *handle);
void listen_asr_free_string(char *value);

#ifdef __cplusplus
}
#endif

#endif

