import { GeminiSummaryProvider, buildSummaryPreview } from "../../../shared/postprocess/src/summaryProvider.mjs";

export { GeminiSummaryProvider, buildSummaryPreview };

if (import.meta.url === `file://${process.argv[1]}`) {
  const provider = process.env.GEMINI_API_KEY
    ? new GeminiSummaryProvider({ apiKey: process.env.GEMINI_API_KEY })
    : null;

  const transcriptText = process.argv.slice(2).join(" ").trim() || "Quick transcript preview for smoke testing.";

  if (!provider) {
    console.log(JSON.stringify(buildSummaryPreview(transcriptText), null, 2));
    process.exit(0);
  }

  provider
    .summarize(transcriptText)
    .then((result) => {
      console.log(JSON.stringify(result, null, 2));
    })
    .catch((error) => {
      console.error(error.message);
      process.exit(1);
    });
}

