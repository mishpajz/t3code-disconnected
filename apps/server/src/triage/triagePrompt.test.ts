// oxlint-disable effecttsgo/node-builtin-import -- reads the repository playbook synchronously to compare it with the bundled copy
import * as NodeFS from "node:fs";
import * as NodePath from "node:path";

import { assert, it } from "@effect/vitest";

import { TRIAGE_PLAYBOOK, withoutPlaybookUpdateCheck } from "./triagePrompt.ts";

it("stays byte-identical to .github/triage/PLAYBOOK.md", () => {
  // Older releases fetch the repository playbook.
  const canonicalPath = NodePath.join(
    import.meta.dirname,
    "../../../../.github/triage/PLAYBOOK.md",
  );
  assert.equal(TRIAGE_PLAYBOOK, NodeFS.readFileSync(canonicalPath, "utf8"));
});

// t3code-disconnected: disconnected builds drop the step that fetches a newer playbook.
it("drops only the newer-playbook check", () => {
  const playbook = withoutPlaybookUpdateCheck(TRIAGE_PLAYBOOK);
  assert.notInclude(playbook, "raw.githubusercontent.com");
  assert.notInclude(playbook, "## 3. Check for a newer playbook");
  assert.include(playbook, "## 2. Read the machine facts");
  assert.include(playbook, "## 4. Get the source");
});
