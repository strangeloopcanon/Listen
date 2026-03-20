#include <jni.h>

#include <string>

#include "listen_asr.h"

extern "C" JNIEXPORT jlong JNICALL
Java_com_listen_local_AsrBridge_loadModel(
  JNIEnv *env,
  jobject,
  jstring model_path,
  jstring language,
  jint threads
) {
  const char *model_path_chars = env->GetStringUTFChars(model_path, nullptr);
  const char *language_chars = env->GetStringUTFChars(language, nullptr);

  listen_asr_model_config config = listen_asr_default_model_config();
  config.language = language_chars;
  config.n_threads = threads;

  listen_asr_handle *handle = nullptr;
  char *error_message = nullptr;
  const int status = listen_asr_load_model(model_path_chars, &config, &handle, &error_message);

  env->ReleaseStringUTFChars(model_path, model_path_chars);
  env->ReleaseStringUTFChars(language, language_chars);

  if (status != 0) {
    jclass exception_class = env->FindClass("java/lang/IllegalStateException");
    env->ThrowNew(exception_class, error_message != nullptr ? error_message : "Failed to load model");
    listen_asr_free_string(error_message);
    return 0;
  }

  return reinterpret_cast<jlong>(handle);
}

extern "C" JNIEXPORT jstring JNICALL
Java_com_listen_local_AsrBridge_transcribeFile(
  JNIEnv *env,
  jobject,
  jlong handle_ptr,
  jstring audio_path,
  jstring source,
  jstring language
) {
  auto *handle = reinterpret_cast<listen_asr_handle *>(handle_ptr);
  const char *audio_path_chars = env->GetStringUTFChars(audio_path, nullptr);
  const char *source_chars = env->GetStringUTFChars(source, nullptr);
  const char *language_chars = env->GetStringUTFChars(language, nullptr);

  listen_asr_chunking_config config = listen_asr_default_chunking_config();
  config.source_kind = source_chars;
  config.language = language_chars;

  char *json_output = nullptr;
  char *error_message = nullptr;
  const int status = listen_asr_transcribe_file(handle, audio_path_chars, &config, &json_output, nullptr, &error_message);

  env->ReleaseStringUTFChars(audio_path, audio_path_chars);
  env->ReleaseStringUTFChars(source, source_chars);
  env->ReleaseStringUTFChars(language, language_chars);

  if (status != 0) {
    jclass exception_class = env->FindClass("java/lang/IllegalStateException");
    env->ThrowNew(exception_class, error_message != nullptr ? error_message : "Transcription failed");
    listen_asr_free_string(error_message);
    return nullptr;
  }

  jstring result = env->NewStringUTF(json_output);
  listen_asr_free_string(json_output);
  return result;
}

extern "C" JNIEXPORT void JNICALL
Java_com_listen_local_AsrBridge_cancel(
  JNIEnv *,
  jobject,
  jlong handle_ptr
) {
  auto *handle = reinterpret_cast<listen_asr_handle *>(handle_ptr);
  listen_asr_cancel(handle);
}

extern "C" JNIEXPORT void JNICALL
Java_com_listen_local_AsrBridge_destroy(
  JNIEnv *,
  jobject,
  jlong handle_ptr
) {
  auto *handle = reinterpret_cast<listen_asr_handle *>(handle_ptr);
  listen_asr_free_handle(handle);
}
