// Pure helpers: words and colours for what lidrun reports. No Raycast imports, so they are easy to test.
import type { Agent, AgentStatus, Status, Thermal } from "./types.ts";

export const ALWAYS_YEAR = 3000;

/** Needs you first, then working, then done. Newest first in each group. */
export function sortAgents(list: Agent[]): Agent[] {
  const rank: Record<AgentStatus, number> = { waiting: 0, working: 1, idle: 2 };
  return [...list].sort((a, b) => rank[a.status] - rank[b.status] || b.lastEventAt.localeCompare(a.lastEventAt));
}

export function groupAgents(list: Agent[]): { title: string; status: AgentStatus; agents: Agent[] }[] {
  const sorted = sortAgents(list);
  const groups: { title: string; status: AgentStatus }[] = [
    { title: "Needs You", status: "waiting" },
    { title: "Working", status: "working" },
    { title: "Your Turn", status: "idle" },
  ];
  return groups
    .map((g) => ({ ...g, agents: sorted.filter((a) => a.status === g.status) }))
    .filter((g) => g.agents.length > 0);
}

export function stateText(a: Agent): string {
  switch (a.status) {
    case "working":
      return a.tool ? `running ${a.tool}` : "working";
    case "waiting":
      return a.tool ? "asking you something" : "needs your OK";
    case "idle":
      return "done, your turn";
  }
}

export function agentTitle(a: Agent): string {
  return a.title?.trim() || a.project;
}

/** "now", "4m", "2h 5m", "3d" */
export function since(iso: string, now: Date = new Date()): string {
  const m = Math.max(0, Math.floor((now.getTime() - new Date(iso).getTime()) / 60000));
  if (m < 1) return "now";
  if (m < 60) return `${m}m`;
  const h = Math.floor(m / 60);
  if (h < 24) return `${h}h ${m % 60}m`;
  return `${Math.floor(h / 24)}d`;
}

export function countLine(list: Agent[]): string {
  const n = (s: AgentStatus) => list.filter((a) => a.status === s).length;
  const parts: string[] = [];
  if (n("waiting")) parts.push(`${n("waiting")} need${n("waiting") === 1 ? "s" : ""} you`);
  if (n("working")) parts.push(`${n("working")} working`);
  if (n("idle")) parts.push(`${n("idle")} your turn`);
  return parts.join(", ") || "No agents";
}

export function heatText(t: Thermal): string {
  return { nominal: "Normal", fair: "Warm", serious: "Hot", critical: "Too hot" }[t];
}

export function stayAwakeAlways(s: Status): boolean {
  return !!s.stayAwakeUntil && new Date(s.stayAwakeUntil).getUTCFullYear() >= ALWAYS_YEAR;
}

/** "Off", "Until I turn it off", "Until 14:30" */
export function stayAwakeText(s: Status, now: Date = new Date()): string {
  if (!s.stayAwakeUntil) return "Off";
  if (stayAwakeAlways(s)) return "Until you turn it off";
  const until = new Date(s.stayAwakeUntil);
  if (until <= now) return "Off";
  const hh = String(until.getHours()).padStart(2, "0");
  const mm = String(until.getMinutes()).padStart(2, "0");
  return `Until ${hh}:${mm}`;
}

/** One line on what the Mac will do right now. */
export function headline(s: Status, agents: Agent[]): { title: string; detail: string } {
  if (!s.config.enabled) return { title: "lidrun is off", detail: "Your Mac sleeps as usual." };
  if (s.plan.blockedBy) {
    const b = s.plan.blockedBy;
    return { title: "Letting your Mac sleep", detail: b.charAt(0).toUpperCase() + b.slice(1) + "." };
  }
  if (s.plan.preventIdleSleep) {
    const working = agents.filter((a) => a.status === "working").length;
    const what =
      working === 0
        ? s.stayAwakeUntil
          ? "Stay awake is on"
          : "An agent needs you"
        : working === 1
          ? "1 agent working"
          : `${working} agents working`;
    return {
      title: "Keeping your Mac awake",
      detail: s.plan.disableLidSleep ? `${what}. You can close the lid.` : `${what}. Keep the lid open.`,
    };
  }
  return { title: "Nothing running", detail: "Your Mac sleeps as usual." };
}

/** Lid closed works only with the helper installed. */
export function lidText(s: Status): string {
  if (!s.config.lidClosedMode) return "Mac sleeps";
  if (!s.helper.installed) return "Needs the helper";
  return "Keeps running";
}

export const jumpLink = (a: Agent) => `lidrun://jump?id=${encodeURIComponent(a.id)}`;
