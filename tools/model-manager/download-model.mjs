import { createWriteStream } from "node:fs";
import { mkdir, readFile, rename, rm, stat } from "node:fs/promises";
import path from "node:path";
import crypto from "node:crypto";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const manifestPath = path.join(__dirname, "models.json");
const manifest = JSON.parse(await readFile(manifestPath, "utf8"));

const requestedId = process.argv[2] ?? manifest.defaultModelId;
const outputDir = process.argv[3] ?? path.join(process.cwd(), "models");
const model = manifest.models.find((entry) => entry.id === requestedId);

if (!model) {
  console.error(`Unknown model id: ${requestedId}`);
  process.exit(1);
}

await mkdir(outputDir, { recursive: true });
const outputPath = path.join(outputDir, model.filename);
const tempOutputPath = `${outputPath}.part`;

try {
  const existing = await stat(outputPath);
  if (existing.size > 0) {
    console.log(`Model already present: ${outputPath}`);
    process.exit(0);
  }
} catch {
  // no-op
}

console.log(`Downloading ${model.id} from ${model.url}`);
const response = await fetch(model.url);

if (!response.ok || !response.body) {
  console.error(`Failed to download model: ${response.status} ${response.statusText}`);
  process.exit(1);
}

const hash = model.sha256 ? crypto.createHash("sha256") : null;

try {
  const writable = createWriteStream(tempOutputPath);
  const readable = Readable.fromWeb(response.body);

  if (hash) {
    readable.on("data", (chunk) => {
      hash.update(chunk);
    });
  }

  await pipeline(readable, writable);

  if (hash) {
    const digest = hash.digest("hex");
    if (digest !== model.sha256) {
      throw new Error(`SHA256 mismatch for ${model.id}. Expected ${model.sha256}, got ${digest}`);
    }
  }

  await rm(outputPath, { force: true });
  await rename(tempOutputPath, outputPath);
  console.log(`Saved model to ${outputPath}`);
} catch (error) {
  await rm(tempOutputPath, { force: true });
  console.error(error instanceof Error ? error.message : String(error));
  process.exit(1);
}
