// Shapes printed by `lidrun status --json` and `lidrun agents --json`.

export type AgentStatus = "working" | "waiting" | "idle";

export interface Agent {
  id: string;
  agent: "claude" | "codex";
  agentName: string;
  sessionID: string;
  status: AgentStatus;
  project: string;
  title?: string;
  cwd?: string;
  host?: string;
  tool?: string;
  pid?: number;
  statusSince: string;
  lastEventAt: string;
}

export type Thermal = "nominal" | "fair" | "serious" | "critical";

export interface Config {
  enabled: boolean;
  lidClosedMode: boolean;
  batteryFloorPercent: number;
  maxThermal: Thermal;
  hotMinutes: number;
  staleMinutes: number;
  staleInFlightMinutes: number;
  waitingGraceMinutes: number;
  keepScreenOn: boolean;
}

export interface Status {
  version: string;
  config: Config;
  plan: { preventIdleSleep: boolean; disableLidSleep: boolean; reasons: string[]; blockedBy?: string };
  snapshot: { onBattery: boolean; batteryPercent?: number; thermal: Thermal; lidClosed: boolean };
  helper: { installed: boolean; reachable: boolean; sleepDisabled: boolean; version?: string };
  stayAwakeUntil?: string;
  assertionHeld: boolean;
}
