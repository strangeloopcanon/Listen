/**
 * @typedef {{
 *   summarize(transcriptText: string, options?: { titleHint?: string; }): Promise<{
 *     title: string;
 *     summary: string;
 *     bullets: string[];
 *     actionItems: string[];
 *     decisions: string[];
 *     openQuestions: string[];
 *     tags: string[];
 *   }>;
 * }} SummaryProvider
 */

const defaultPrompt = `
You are generating structured meeting takeaways from a transcript.
Return strict JSON with this shape:
{
  "title": string,
  "summary": string,
  "bullets": string[],
  "actionItems": string[],
  "decisions": string[],
  "openQuestions": string[],
  "tags": string[]
}

Keep the output concise, grounded in the transcript, and never invent facts.
`.trim();

export class GeminiSummaryProvider {
  /**
   * @param {{ apiKey: string; model?: string; endpoint?: string; }} config
   */
  constructor(config) {
    this.apiKey = config.apiKey;
    this.model = config.model ?? "gemini-2.5-flash";
    this.endpoint =
      config.endpoint ??
      `https://generativelanguage.googleapis.com/v1beta/models/${this.model}:generateContent?key=${this.apiKey}`;
  }

  /**
   * @param {string} transcriptText
   * @param {{ titleHint?: string; }} [options]
   */
  async summarize(transcriptText, options = {}) {
    if (!transcriptText.trim()) {
      throw new Error("Cannot summarize an empty transcript.");
    }

    const body = {
      systemInstruction: {
        parts: [{ text: defaultPrompt }]
      },
      contents: [
        {
          role: "user",
          parts: [
            {
              text: [
                options.titleHint ? `Title hint: ${options.titleHint}` : "",
                "Transcript:",
                transcriptText
              ]
                .filter(Boolean)
                .join("\n\n")
            }
          ]
        }
      ],
      generationConfig: {
        temperature: 0.2,
        responseMimeType: "application/json"
      }
    };

    const response = await fetch(this.endpoint, {
      method: "POST",
      headers: {
        "content-type": "application/json"
      },
      body: JSON.stringify(body)
    });

    if (!response.ok) {
      const errorText = await response.text();
      throw new Error(`Gemini summary request failed: ${response.status} ${response.statusText}\n${errorText}`);
    }

    const payload = await response.json();
    const text = payload?.candidates?.[0]?.content?.parts?.map((part) => part.text).join("") ?? "";
    if (!text) {
      throw new Error("Gemini summary response did not include text content.");
    }
    return JSON.parse(text);
  }
}

export class NoopSummaryProvider {
  async summarize() {
    throw new Error("No summary provider has been configured.");
  }
}

/**
 * @param {string} transcriptText
 */
export function buildSummaryPreview(transcriptText) {
  return {
    title: "Transcript Summary Preview",
    summary: transcriptText.slice(0, 240),
    bullets: [],
    actionItems: [],
    decisions: [],
    openQuestions: [],
    tags: ["preview"]
  };
}

