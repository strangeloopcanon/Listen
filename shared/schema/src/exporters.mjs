import { flattenTranscriptText, mergeSegments } from "./session.mjs";

/**
 * @param {import("./session.mjs").Session} session
 * @returns {{ md: string; txt: string; json: string; srt: string; vtt: string; }}
 */
export function buildSessionExports(session) {
  const segments = mergeSegments(session.segments);
  const md = renderMarkdown(session, segments);
  const txt = flattenTranscriptText({ ...session, segments });
  const json = JSON.stringify({ ...session, segments, exports: {} }, null, 2);
  const srt = renderSrt(segments);
  const vtt = renderVtt(segments);
  return { md, txt, json, srt, vtt };
}

/**
 * @param {import("./session.mjs").TranscriptSegment[]} segments
 */
export function renderSrt(segments) {
  return mergeSegments(segments)
    .map((segment, index) => {
      return [
        String(index + 1),
        `${formatTimestampMs(segment.startMs, ",")} --> ${formatTimestampMs(segment.endMs, ",")}`,
        `${segment.source === "mic" ? "Me" : "System"}: ${segment.text}`
      ].join("\n");
    })
    .join("\n\n");
}

/**
 * @param {import("./session.mjs").TranscriptSegment[]} segments
 */
export function renderVtt(segments) {
  const body = mergeSegments(segments)
    .map((segment) => {
      return `${formatTimestampMs(segment.startMs, ".")} --> ${formatTimestampMs(segment.endMs, ".")}\n${segment.source}: ${segment.text}`;
    })
    .join("\n\n");
  return `WEBVTT\n\n${body}`;
}

/**
 * @param {number} ms
 * @param {","|"."} fractionalSeparator
 * @returns {string}
 */
export function formatTimestampMs(ms, fractionalSeparator = ",") {
  const clamped = Math.max(0, Math.floor(ms));
  const hours = Math.floor(clamped / 3_600_000);
  const minutes = Math.floor((clamped % 3_600_000) / 60_000);
  const seconds = Math.floor((clamped % 60_000) / 1_000);
  const millis = clamped % 1_000;
  return `${pad(hours)}:${pad(minutes)}:${pad(seconds)}${fractionalSeparator}${String(millis).padStart(3, "0")}`;
}

/**
 * @param {number} value
 * @returns {string}
 */
function pad(value) {
  return String(value).padStart(2, "0");
}

/**
 * @param {import("./session.mjs").Session} session
 * @param {import("./session.mjs").TranscriptSegment[]} segments
 */
function renderMarkdown(session, segments) {
  const sources = session.sources.map((source) => source.id).join(", ") || "none";
  const startedAt = new Date(session.startedAt).toLocaleString();
  const endedAt = session.endedAt ? new Date(session.endedAt).toLocaleString() : "In progress";
  const body = mergeSegments(segments)
    .map((segment) => `- \`${formatTimestampMs(segment.startMs, ".")}\` **${segment.source === "mic" ? "Mic" : "System"}**: ${segment.text}`)
    .join("\n");

  return `# Listen Transcript

- Started: ${startedAt}
- Ended: ${endedAt}
- Sources: ${sources}
- Segments: ${segments.length}

## Transcript

${body}`;
}
