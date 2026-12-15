import {
  Action,
  ActionPanel,
  closeMainWindow,
  Color,
  Icon,
  Keyboard,
  List,
  open,
  showToast,
  Toast,
} from "@raycast/api";
import { run } from "../lib/cli.ts";
import { agentTitle, jumpLink, since, stateText } from "../lib/format.ts";
import type { Agent, AgentStatus } from "../lib/types.ts";

export const statusColor: Record<AgentStatus, Color> = {
  waiting: Color.Orange,
  working: Color.Green,
  idle: Color.Blue,
};

const statusIcon: Record<AgentStatus, Icon> = {
  waiting: Icon.ExclamationMark,
  working: Icon.CircleProgress50,
  idle: Icon.CircleFilled,
};

export async function goTo(a: Agent) {
  await closeMainWindow({ clearRootSearch: true });
  await open(jumpLink(a));
}

export function AgentItem(props: { agent: Agent; bin?: string; onChange: () => void; extraActions?: React.ReactNode }) {
  const a = props.agent;
  const where = a.host ? `Go to ${a.host}` : "Show in Finder";
  return (
    <List.Item
      id={a.id}
      icon={{ source: statusIcon[a.status], tintColor: statusColor[a.status] }}
      title={agentTitle(a)}
      subtitle={a.title ? a.project : undefined}
      keywords={[a.project, a.agentName, a.host ?? "", a.cwd ?? ""]}
      accessories={[
        { tag: { value: stateText(a), color: statusColor[a.status] } },
        { text: a.host ?? a.agentName, tooltip: `${a.agentName}${a.host ? ` in ${a.host}` : ""}` },
        { text: since(a.statusSince), tooltip: "Since the last change" },
      ]}
      actions={
        <ActionPanel>
          <ActionPanel.Section title={agentTitle(a)}>
            {a.host ? (
              <Action title={where} icon={Icon.AppWindow} onAction={() => goTo(a)} />
            ) : a.cwd ? (
              <Action.ShowInFinder path={a.cwd} />
            ) : null}
            {a.cwd && a.host ? <Action.ShowInFinder path={a.cwd} shortcut={{ modifiers: ["cmd"], key: "f" }} /> : null}
            {a.cwd ? (
              <Action.CopyToClipboard
                title="Copy Folder Path"
                content={a.cwd}
                shortcut={Keyboard.Shortcut.Common.Copy}
              />
            ) : null}
            <Action.CopyToClipboard
              title="Copy Session ID"
              content={a.sessionID}
              shortcut={Keyboard.Shortcut.Common.CopyName}
            />
          </ActionPanel.Section>
          {props.extraActions}
          <ActionPanel.Section>
            <Action
              title="Refresh"
              icon={Icon.ArrowClockwise}
              shortcut={Keyboard.Shortcut.Common.Refresh}
              onAction={props.onChange}
            />
            <Action
              title="Forget This Session"
              icon={Icon.Trash}
              style={Action.Style.Destructive}
              shortcut={Keyboard.Shortcut.Common.Remove}
              onAction={async () => {
                try {
                  await run(props.bin, ["forget", a.id]);
                  await showToast({ style: Toast.Style.Success, title: "Forgot it" });
                  props.onChange();
                } catch (e) {
                  await showToast({ style: Toast.Style.Failure, title: "Couldn't forget it", message: String(e) });
                }
              }}
            />
          </ActionPanel.Section>
        </ActionPanel>
      }
    />
  );
}
