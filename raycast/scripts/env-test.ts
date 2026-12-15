// Runs with a bare environment (like Raycast does): finds the real lidrun CLI and reads its JSON.
// Run: npm test   (needs Lidrun installed and running)
import assert from "node:assert/strict";
import { findLidrun, getAgents, getStatus } from "../src/lib/cli.ts";

assert.equal(process.env.PATH, undefined, "run with env -i");
const bin = findLidrun();
assert.ok(bin, "lidrun CLI not found");
const s = await getStatus(bin);
assert.equal(typeof s.config.enabled, "boolean");
const agents = await getAgents(bin);
assert.ok(Array.isArray(agents));
for (const a of agents) assert.ok(a.id.includes(":") && ["working", "waiting", "idle"].includes(a.status));
console.log(
  `ok  bare env: ${bin}, lidrun ${s.version}, ${agents.length} agents, ${agents.filter((a) => a.title).length} with names`,
);
