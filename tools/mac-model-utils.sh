#!/usr/bin/env bash

listen_model_path_for_id() {
  local root="$1"
  local model_id="$2"

  case "$model_id" in
    ggml-base.en) printf "%s" "$root/models/ggml-base.en.bin" ;;
    ggml-small.en) printf "%s" "$root/models/ggml-small.en.bin" ;;
    ggml-small.en-q5_1) printf "%s" "$root/models/ggml-small.en-q5_1.bin" ;;
    ggml-large-v3-turbo) printf "%s" "$root/models/ggml-large-v3-turbo.bin" ;;
    *) return 1 ;;
  esac
}

listen_find_local_model() {
  local root="$1"
  local candidate=""

  for candidate in \
    "$root/models/ggml-small.en.bin" \
    "$root/models/ggml-base.en.bin" \
    "$root/models/ggml-small.en-q5_1.bin" \
    "$root/models/ggml-large-v3-turbo.bin"
  do
    if [[ -f "$candidate" ]]; then
      printf "%s" "$candidate"
      return 0
    fi
  done

  return 1
}
