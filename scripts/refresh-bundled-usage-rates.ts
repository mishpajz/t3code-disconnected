#!/usr/bin/env node
// oxlint-disable effecttsgo/node-builtin-import, effecttsgo/global-console, effecttsgo/global-fetch, effecttsgo/global-date -- A one-shot maintainer script; synchronous Node APIs keep it small.
// t3code-disconnected: regenerates apps/server/src/usage/usageBundledRates.ts from LiteLLM's price
// list. The app never fetches prices; a maintainer runs this by hand. Pass a downloaded copy of the
// JSON as the first argument to skip the download.
import * as NodeFS from "node:fs";
import * as NodePath from "node:path";

const SOURCE =
  "https://raw.githubusercontent.com/BerriAI/litellm/main/model_prices_and_context_window.json";
const TARGET = NodePath.join(import.meta.dirname, "../apps/server/src/usage/usageBundledRates.ts");

// Models already in the snapshot stay; these families pull in new releases. Domain and modality
// variants (healthcare, law, cyber, live, tts) are not models T3 Code runs.
const FAMILIES =
  /^(gpt-\d+(\.\d+)?-(sol|luna|terra|astra)|gpt-5\.[6-9]|gemini-\d+-(argon|carbon|neon|hydrogen)|gemini-\d+\.\d+-(flash|pro)|claude-(fable|opus|sonnet|haiku)-\d+(-\d+)?|gpt-daybreak-(blue|red)-latest)$/;
const PREFIXES = ["", "openai/", "anthropic/", "gemini/"];
// Fields parseRateTable reads (usagePricing.ts).
const KEEP_FIELD =
  /^(input_cost_per_token|output_cost_per_token|cache_read_input_token_cost|cache_creation_input_token_cost(_above_1hr)?)(_above_\d+k_tokens)?(_priority|_ultrafast)?$/;

type Entry = Record<string, unknown>;

const loadSource = async (): Promise<Record<string, Entry>> => {
  const file = process.argv[2];
  if (file !== undefined) return JSON.parse(NodeFS.readFileSync(file, "utf8"));
  const response = await fetch(SOURCE);
  if (!response.ok) throw new Error(`${SOURCE}: HTTP ${response.status}`);
  return (await response.json()) as Record<string, Entry>;
};

const previous = NodeFS.readFileSync(TARGET, "utf8");
const previousModels = [...previous.matchAll(/^ {2}"([^"]+)": \{$/gm)].map((match) => match[1]!);
const previousFast = new Map(
  [...previous.matchAll(/^ {2}"([^"]+)": \{\n((?: {4}.*\n)*?) {2}\},?$/gm)].flatMap((match) => {
    const fast = /^ {6}fast: ([\d.]+),$/m.exec(match[2]!);
    return fast === null ? [] : [[match[1]!, Number(fast[1])] as const];
  }),
);

const source = await loadSource();
const models = new Set(previousModels);
for (const name of Object.keys(source)) {
  const bare = name.slice(name.indexOf("/") + 1);
  if (PREFIXES.some((prefix) => name === prefix + bare) && FAMILIES.test(bare)) models.add(bare);
}

const formatNumber = (value: number) => (value < 1e-3 ? value.toExponential() : String(value));
const lines: string[] = [];
const missing: string[] = [];
for (const model of [...models].toSorted()) {
  const entry = PREFIXES.map((prefix) => source[prefix + model]).find(
    (candidate) => typeof candidate?.["input_cost_per_token"] === "number",
  );
  if (entry === undefined) {
    missing.push(model);
    continue;
  }
  lines.push(`  "${model}": {`);
  for (const [field, value] of Object.entries(entry)) {
    if (KEEP_FIELD.test(field) && typeof value === "number") {
      lines.push(`    ${field}: ${formatNumber(value)},`);
    }
  }
  const specific = entry["provider_specific_entry"] as Entry | undefined;
  // LiteLLM sometimes drops a fast multiplier; keep the old one so fast mode isn't underpriced.
  const fast = typeof specific?.["fast"] === "number" ? specific["fast"] : previousFast.get(model);
  if (fast !== undefined)
    lines.push("    provider_specific_entry: {", `      fast: ${fast},`, "    },");
  lines.push("  },");
}

const today = new Date().toISOString().slice(0, 10);
NodeFS.writeFileSync(
  TARGET,
  `import { parseRateTable } from "./usagePricing.ts";

// t3code-disconnected: reduced LiteLLM snapshot (${today}) from scripts/refresh-bundled-usage-rates.ts.
// Source: ${SOURCE}
// Only fields parseRateTable reads. Unknown models stay unpriced; provider-reported costs and
// user overrides take precedence.
export const BUNDLED_USAGE_RATES = parseRateTable({
${lines.join("\n")}
});
`,
);
console.log(
  `Wrote ${models.size - missing.length} models to ${NodePath.relative(process.cwd(), TARGET)}`,
);
if (missing.length > 0) console.log(`Not in LiteLLM, dropped: ${missing.join(", ")}`);
