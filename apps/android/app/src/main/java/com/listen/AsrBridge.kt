package com.listen.local

object AsrBridge {
    init {
        System.loadLibrary("listen_jni")
    }

    external fun loadModel(modelPath: String, language: String = "en", threads: Int = 4): Long
    external fun transcribeFile(handle: Long, audioPath: String, source: String = "mic", language: String = "en"): String
    external fun cancel(handle: Long)
    external fun destroy(handle: Long)
}
