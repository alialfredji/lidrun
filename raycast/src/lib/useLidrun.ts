import { useCachedPromise } from "@raycast/utils";
import { useEffect } from "react";
import { getAgents, getStatus } from "./cli.ts";
import { lidrunBin } from "./prefs.ts";

/** Status and agents, refreshed every 3 seconds while the command is open. */
export function useLidrun(opts: { status?: boolean; agents?: boolean } = { status: true, agents: true }) {
  const bin = lidrunBin();
  const status = useCachedPromise((b?: string) => getStatus(b), [bin], { execute: opts.status !== false });
  const agents = useCachedPromise((b?: string) => getAgents(b), [bin], { execute: opts.agents !== false });
  useEffect(() => {
    const t = setInterval(() => {
      if (opts.status !== false) status.revalidate();
      if (opts.agents !== false) agents.revalidate();
    }, 3000);
    return () => clearInterval(t);
  }, []);
  const refresh = () => {
    status.revalidate();
    agents.revalidate();
  };
  return { bin, status, agents, refresh, error: status.error ?? agents.error };
}
