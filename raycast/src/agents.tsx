import { List } from "@raycast/api";
import { AgentItem } from "./components/AgentItem.tsx";
import { MissingList } from "./components/Missing.tsx";
import { countLine, groupAgents } from "./lib/format.ts";
import { useLidrun } from "./lib/useLidrun.ts";

export default function Command() {
  const { bin, agents, refresh, error } = useLidrun({ agents: true, status: false });
  if (error && !agents.data) return <MissingList error={error} />;
  const list = agents.data ?? [];
  return (
    <List isLoading={agents.isLoading} searchBarPlaceholder="Search by session name, project or app">
      <List.EmptyView title="No agents yet" description="Start Claude Code or Codex in any terminal." />
      {groupAgents(list).map((g) => (
        <List.Section key={g.status} title={g.title} subtitle={String(g.agents.length)}>
          {g.agents.map((a) => (
            <AgentItem key={a.id} agent={a} bin={bin} onChange={refresh} />
          ))}
        </List.Section>
      ))}
      {list.length > 0 ? <List.Section title={countLine(list)} /> : null}
    </List>
  );
}
