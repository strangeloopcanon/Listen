import crypto from "node:crypto";

export const SOURCE_KINDS = /** @type {const} */ (["mic", "system"]);
export const QUALITY_FLAGS = /** @type {const} */ (["empty", "noisy", "interrupted", "low-confidence", "partial-capture"]);

/**
 * @typedef {"mic"|"system"} SourceKind
 */

/**
 * @typedef {{
 *   id: SourceKind;
 *   rawPath: string;
 *   asrInputPath: string;
 *   sampleRateHz: number;
 *   channels: number;
 *   offsetMs: number;
 * }} SourceTrack
 */

/**
 * @typedef {{
 *   source: SourceKind;
 *   startMs: number;
 *   endMs: number;
 *   speaker?: string;
 *   text: string;
 *   confidence?: number;
 * }} TranscriptSegment
 */

/**
 * @typedef {{
 *   title: string;
 *   summary: string;
 *   bullets: string[];
 *   actionItems: string[];
 *   decisions: string[];
 *   openQuestions: string[];
 *   tags: string[];
 * }} Takeaways
 */

/**
 * @typedef {{
 *   source: SourceKind;
 *   audioDurationMs: number;
 *   wallTimeMs: number;
 *   peakRssBytes?: number;
 *   segmentCount: number;
 * }} TranscriptionSourceRun
 */

/**
 * @typedef {{
 *   modelName: string;
 *   chunkMs: number;
 *   overlapMs: number;
 *   sourceRuns: TranscriptionSourceRun[];
 *   totalWallTimeMs: number;
 * }} TranscriptionRun
 */

/**
 * @typedef {{
 *   id: string;
 *   startedAt: string;
 *   endedAt?: string;
 *   device: { platform: "mac"|"android"; model?: string; appVersion: string };
 *   sources: SourceTrack[];
 *   segments: TranscriptSegment[];
 *   exports: { md?: string; txt?: string; json?: string; srt?: string; vtt?: string };
 *   transcriptionRun?: TranscriptionRun;
 *   takeaways?: Takeaways;
 *   qualityFlags?: Array<"empty"|"noisy"|"interrupted"|"low-confidence"|"partial-capture">;
 * }} Session
 */

/**
 * @param {{ platform: "mac"|"android"; model?: string; appVersion: string; startedAt?: string; id?: string; }} device
 * @returns {Session}
 */
export function createSession(device) {
  return {
    id: device.id ?? crypto.randomUUID(),
    startedAt: device.startedAt ?? new Date().toISOString(),
    device: {
      platform: device.platform,
      model: device.model,
      appVersion: device.appVersion
    },
    sources: [],
    segments: [],
    exports: {}
  };
}

/**
 * @param {Session} session
 * @param {SourceTrack} source
 * @returns {Session}
 */
export function addSourceTrack(session, source) {
  assertSourceTrack(source);
  session.sources.push(source);
  return session;
}

/**
 * @param {TranscriptSegment[]} segments
 * @returns {TranscriptSegment[]}
 */
export function sortSegments(segments) {
  return [...segments].sort((left, right) => {
    if (left.startMs !== right.startMs) {
      return left.startMs - right.startMs;
    }
    if (left.endMs !== right.endMs) {
      return left.endMs - right.endMs;
    }
    return left.source.localeCompare(right.source);
  });
}

/**
 * @param {TranscriptSegment[]} segments
 * @returns {TranscriptSegment[]}
 */
export function mergeSegments(segments) {
  const ordered = sortSegments(segments);
  /** @type {TranscriptSegment[]} */
  const merged = [];

  for (const segment of ordered) {
    assertSegment(segment);

    const text = normalizeWhitespace(segment.text);
    if (!text) {
      continue;
    }

    const previous = merged.at(-1);
    if (
      previous &&
      previous.source === segment.source &&
      previous.speaker === segment.speaker &&
      segment.startMs <= previous.endMs + 250
    ) {
      const previousNorm = normalizeForOverlap(previous.text);
      const currentNorm = normalizeForOverlap(text);

      if (previousNorm === currentNorm) {
        previous.endMs = Math.max(previous.endMs, segment.endMs);
        previous.confidence = combineConfidence(previous.confidence, segment.confidence);
        continue;
      }

      const overlapWords = longestWordOverlap(previous.text, text);
      if (overlapWords >= 2) {
        const trimmed = trimWordOverlap(previous.text, text, overlapWords);
        previous.text = normalizeWhitespace(trimmed);
        previous.endMs = Math.max(previous.endMs, segment.endMs);
        previous.confidence = combineConfidence(previous.confidence, segment.confidence);
        continue;
      }
    }

    merged.push({
      ...segment,
      text
    });
  }

  return merged;
}

/**
 * @param {Session} session
 * @returns {Session}
 */
export function finalizeSession(session) {
  assertSessionShape(session);
  session.segments = mergeSegments(session.segments);
  session.qualityFlags = qualityFlagsForSession(session);
  return session;
}

/**
 * @param {Session} session
 * @returns {string[]}
 */
export function qualityFlagsForSession(session) {
  const flags = new Set();
  if (session.segments.length === 0) {
    flags.add("empty");
  }
  const confidences = session.segments.map((segment) => segment.confidence).filter((value) => typeof value === "number");
  if (confidences.length > 0) {
    const average = confidences.reduce((sum, value) => sum + value, 0) / confidences.length;
    if (average < 0.45) {
      flags.add("low-confidence");
    }
  }
  return [...flags];
}

/**
 * @param {Session} session
 * @returns {string}
 */
export function flattenTranscriptText(session) {
  return mergeSegments(session.segments)
    .map((segment) => `[${segment.source}] ${segment.text}`)
    .join("\n");
}

/**
 * @param {unknown} value
 */
export function assertSessionShape(value) {
  if (!value || typeof value !== "object") {
    throw new TypeError("Session must be an object.");
  }

  const session = /** @type {Session} */ (value);

  if (!session.id || typeof session.id !== "string") {
    throw new TypeError("Session id must be a non-empty string.");
  }
  if (!session.startedAt || Number.isNaN(Date.parse(session.startedAt))) {
    throw new TypeError("Session startedAt must be an ISO date.");
  }
  if (!session.device || (session.device.platform !== "mac" && session.device.platform !== "android")) {
    throw new TypeError("Session device.platform must be 'mac' or 'android'.");
  }
  if (!Array.isArray(session.sources) || !Array.isArray(session.segments)) {
    throw new TypeError("Session sources and segments must be arrays.");
  }
  for (const source of session.sources) {
    assertSourceTrack(source);
  }
  for (const segment of session.segments) {
    assertSegment(segment);
  }
}

/**
 * @param {unknown} value
 */
export function assertSourceTrack(value) {
  if (!value || typeof value !== "object") {
    throw new TypeError("SourceTrack must be an object.");
  }
  const source = /** @type {SourceTrack} */ (value);
  if (!SOURCE_KINDS.includes(source.id)) {
    throw new TypeError(`Unsupported source kind: ${String(source.id)}`);
  }
  if (!source.rawPath || !source.asrInputPath) {
    throw new TypeError("SourceTrack paths must be non-empty.");
  }
}

/**
 * @param {unknown} value
 */
export function assertSegment(value) {
  if (!value || typeof value !== "object") {
    throw new TypeError("TranscriptSegment must be an object.");
  }
  const segment = /** @type {TranscriptSegment} */ (value);
  if (!SOURCE_KINDS.includes(segment.source)) {
    throw new TypeError(`Unsupported segment source: ${String(segment.source)}`);
  }
  if (typeof segment.startMs !== "number" || typeof segment.endMs !== "number" || segment.endMs < segment.startMs) {
    throw new TypeError("TranscriptSegment start/end must be valid millisecond offsets.");
  }
  if (typeof segment.text !== "string") {
    throw new TypeError("TranscriptSegment text must be a string.");
  }
}

/**
 * @param {string} text
 * @returns {string}
 */
export function normalizeWhitespace(text) {
  return text.replace(/\s+/g, " ").trim();
}

/**
 * @param {string} text
 * @returns {string}
 */
export function normalizeForOverlap(text) {
  return normalizeWhitespace(text).toLowerCase();
}

/**
 * @param {number | undefined} left
 * @param {number | undefined} right
 * @returns {number | undefined}
 */
export function combineConfidence(left, right) {
  if (typeof left !== "number") {
    return right;
  }
  if (typeof right !== "number") {
    return left;
  }
  return Number(((left + right) / 2).toFixed(4));
}

/**
 * @param {string} left
 * @param {string} right
 * @returns {number}
 */
function longestWordOverlap(left, right) {
  const leftWords = normalizeForOverlap(left).split(" ").filter(Boolean);
  const rightWords = normalizeForOverlap(right).split(" ").filter(Boolean);
  const maxLength = Math.min(leftWords.length, rightWords.length);
  for (let count = maxLength; count >= 1; count -= 1) {
    const leftSuffix = leftWords.slice(-count).join(" ");
    const rightPrefix = rightWords.slice(0, count).join(" ");
    if (leftSuffix === rightPrefix) {
      return count;
    }
  }
  return 0;
}

/**
 * @param {string} previousText
 * @param {string} currentText
 * @param {number} overlapWords
 * @returns {string}
 */
function trimWordOverlap(previousText, currentText, overlapWords) {
  const currentWords = normalizeWhitespace(currentText).split(" ").filter(Boolean);
  return `${previousText} ${currentWords.slice(overlapWords).join(" ")}`.trim();
}
