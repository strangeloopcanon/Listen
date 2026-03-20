package com.listen.local

data class Session(
    val id: String,
    val startedAt: String,
    val endedAt: String? = null,
    val device: SessionDevice,
    val sources: List<SourceTrack> = emptyList(),
    val segments: List<TranscriptSegment> = emptyList(),
    val exports: SessionExports = SessionExports(),
    val qualityFlags: List<String> = emptyList()
)

data class SessionDevice(
    val platform: String = "android",
    val model: String? = null,
    val appVersion: String
)

data class SourceTrack(
    val id: String,
    val rawPath: String,
    val asrInputPath: String,
    val sampleRateHz: Int,
    val channels: Int,
    val offsetMs: Int
)

data class TranscriptSegment(
    val source: String,
    val startMs: Int,
    val endMs: Int,
    val text: String,
    val confidence: Double? = null
)

data class SessionExports(
    val md: String? = null,
    val txt: String? = null,
    val json: String? = null,
    val srt: String? = null,
    val vtt: String? = null
)
