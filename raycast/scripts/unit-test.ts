// Unit tests for the pure helpers. Run: npm test
import assert from "node:assert/strict";
import { countLine, groupAgents, headline, jumpLink, since, stateText, stayAwakeText } from "../src/lib/format.ts";
import type { Agent, Status } from "../src/lib/types.ts";

let passed = 0;
function test(name: string, fn: () => void) {
  fn();
  passed++;
  console.log(`ok  ${name}`);
}

const now = new Date("2026-12-15T12:00:00Z");
const agent = (id: string, status: Agent["status"], minsAgo: number, extra: Partial<Agent> = {}): Agent => {
  const t = new Date(now.getTime() - minsAgo * 60000).toISOString();
  return {
    id: `claude:${id}`,
    agent: "claude",
    agentName: "Claude Code",
    sessionID: id,
    status,
    project: "shop",
    statusSince: t,
    lastEventAt: t,
    ...extra,
  };
};

test("needs you first, then working, then your turn, newest first", () => {
  const g = groupAgents([
    agent("a", "idle", 1),
    agent("b", "working", 5),
    agent("c", "waiting", 9),
    agent("d", "idle", 0),
  ]);
  assert.deepEqual(
    g.map((x) => x.title),
    ["Needs You", "Working", "Your Turn"],
  );
  assert.deepEqual(
    g[2].agents.map((a) => a.sessionID),
    ["d", "a"],
  );
});

test("state words", () => {
  assert.equal(stateText(agent("a", "waiting", 0, { tool: "AskUserQuestion" })), "asking you something");
  assert.equal(stateText(agent("a", "waiting", 0)), "needs your OK");
  assert.equal(stateText(agent("a", "working", 0, { tool: "Bash" })), "running Bash");
  assert.equal(stateText(agent("a", "idle", 0)), "done, your turn");
});

test("count line", () => {
  assert.equal(
    countLine([agent("a", "waiting", 0), agent("b", "working", 0), agent("c", "idle", 0), agent("d", "idle", 0)]),
    "1 needs you, 1 working, 2 your turn",
  );
  assert.equal(countLine([]), "No agents");
});

test("since", () => {
  assert.equal(since(now.toISOString(), now), "now");
  assert.equal(since(new Date(now.getTime() - 125 * 60000).toISOString(), now), "2h 5m");
  assert.equal(since(new Date(now.getTime() - 50 * 3600000).toISOString(), now), "2d");
});

const base: Status = {
  version: "0.4.0",
  config: {
    enabled: true,
    lidClosedMode: true,
    batteryFloorPercent: 20,
    maxThermal: "serious",
    hotMinutes: 5,
    staleMinutes: 10,
    staleInFlightMinutes: 45,
    waitingGraceMinutes: 5,
    keepScreenOn: false,
  },
  plan: { preventIdleSleep: true, disableLidSleep: true, reasons: [] },
  snapshot: { onBattery: true, batteryPercent: 70, thermal: "nominal", lidClosed: false },
  helper: { installed: true, reachable: true, sleepDisabled: false },
  assertionHeld: true,
};

test("stay awake words", () => {
  assert.equal(stayAwakeText(base, now), "Off");
  assert.equal(stayAwakeText({ ...base, stayAwakeUntil: "3000-01-01T00:00:00Z" }, now), "Until you turn it off");
  assert.match(stayAwakeText({ ...base, stayAwakeUntil: "2026-12-15T13:30:00Z" }, now), /^Until \d\d:\d\d$/);
});

test("headline", () => {
  assert.equal(headline({ ...base, config: { ...base.config, enabled: false } }, []).title, "lidrun is off");
  assert.equal(headline(base, [agent("a", "working", 0)]).detail, "1 agent working. You can close the lid.");
  assert.equal(
    headline({ ...base, plan: { ...base.plan, blockedBy: "battery at 18%" } }, []).detail,
    "Battery at 18%.",
  );
});

test("jump link escapes the id", () => {
  assert.equal(jumpLink(agent("ab:c", "idle", 0)), "lidrun://jump?id=claude%3Aab%3Ac");
});

console.log(`\n${passed} passed`);
