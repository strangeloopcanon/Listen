import test from "node:test";
import assert from "node:assert/strict";

import {
  addSourceTrack,
  buildSessionExports,
  createSession,
  finalizeSession,
  formatTimestampMs,
  mergeSegments
} from "../src/index.mjs";

test("mergeSegments deduplicates overlapping chunk output", () => {
  const merged = mergeSegments([
    { source: "mic", startMs: 0, endMs: 1_200, text: "hello there how are", confidence: 0.62 },
    { source: "mic", startMs: 1_000, endMs: 2_000, text: "how are you doing today", confidence: 0.71 }
  ]);

  assert.equal(merged.length, 1);
  assert.equal(merged[0].text, "hello there how are you doing today");
});

test("finalizeSession assigns low-confidence when the transcript average is poor", () => {
  const session = createSession({ platform: "mac", appVersion: "0.1.0" });
  addSourceTrack(session, {
    id: "mic",
    rawPath: "/tmp/raw.wav",
    asrInputPath: "/tmp/mono.wav",
    sampleRateHz: 16_000,
    channels: 1,
    offsetMs: 0
  });
  session.segments.push({ source: "mic", startMs: 0, endMs: 500, text: "test", confidence: 0.2 });

  const finalized = finalizeSession(session);
  assert.deepEqual(finalized.qualityFlags, ["low-confidence"]);
});

test("buildSessionExports renders markdown, text, json, srt, and vtt", () => {
  const session = createSession({ platform: "android", appVersion: "0.1.0" });
  addSourceTrack(session, {
    id: "system",
    rawPath: "/tmp/system.wav",
    asrInputPath: "/tmp/system-16k.wav",
    sampleRateHz: 16_000,
    channels: 1,
    offsetMs: 0
  });
  session.segments.push({ source: "system", startMs: 0, endMs: 1_500, text: "hello world", confidence: 0.9 });

  const exports = buildSessionExports(session);

  assert.match(exports.md, /# Listen Transcript/);
  assert.match(exports.txt, /\[system\] hello world/);
  assert.match(exports.json, /"segments"/);
  assert.match(exports.srt, /System: hello world/);
  assert.match(exports.vtt, /WEBVTT/);
});

test("formatTimestampMs renders both SRT and VTT forms", () => {
  assert.equal(formatTimestampMs(3_723_004, ","), "01:02:03,004");
  assert.equal(formatTimestampMs(3_723_004, "."), "01:02:03.004");
});
