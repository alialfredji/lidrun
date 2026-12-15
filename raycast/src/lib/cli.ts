// Runs the lidrun CLI. Raycast starts commands with a bare PATH, so the binary is found by full path.
import { execFile } from "node:child_process";
import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { Agent, Status } from "./types.ts";

export const APP_CLI = "/Applications/Lidrun.app/Contents/Resources/bin/lidrun";

export function findLidrun(custom?: string): string | undefined {
  const expand = (p: string) => (p.startsWith("~/") ? join(homedir(), p.slice(2)) : p);
  const candidates = [custom?.trim() ? expand(custom.trim()) : "", join(homedir(), ".local/bin/lidrun"), APP_CLI];
  return candidates.find((p) => p && existsSync(p));
}

export class LidrunMissing extends Error {
  constructor() {
    super("lidrun isn't installed. Install the Lidrun app first.");
  }
}

export function run(bin: string | undefined, args: string[], timeout = 8000): Promise<string> {
  if (!bin) return Promise.reject(new LidrunMissing());
  return new Promise((resolve, reject) => {
    execFile(bin, args, { timeout, env: { ...process.env, HOME: homedir() } }, (err, stdout, stderr) => {
      if (err) {
        const msg = (stderr || err.message).replace(/^lidrun: /, "").trim();
        reject(new Error(msg || "lidrun failed"));
      } else resolve(stdout);
    });
  });
}

export async function getStatus(bin?: string): Promise<Status> {
  return JSON.parse(await run(bin, ["status", "--json"])) as Status;
}

export class LidrunTooOld extends Error {
  constructor() {
    super("This needs Lidrun 0.4 or newer. Update the Lidrun app.");
  }
}

export async function getAgents(bin?: string): Promise<Agent[]> {
  const out = await run(bin, ["agents", "--json"]).catch((e: Error) => {
    throw /usage|unknown/i.test(e.message) ? new LidrunTooOld() : e;
  });
  if (!out.trim().startsWith("[")) throw new LidrunTooOld();
  return JSON.parse(out) as Agent[];
}
