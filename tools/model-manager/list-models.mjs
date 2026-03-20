import { readFile } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const manifestPath = path.join(__dirname, "models.json");
const manifest = JSON.parse(await readFile(manifestPath, "utf8"));

console.log(`Default model: ${manifest.defaultModelId}`);
for (const model of manifest.models) {
  console.log(`${model.id}: ${model.description}`);
  console.log(`  file: ${model.filename}`);
  console.log(`  recommended for: ${model.recommendedFor.join(", ")}`);
}

