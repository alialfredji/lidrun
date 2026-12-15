import { Action, ActionPanel, Color, Icon, Keyboard, List, open } from "@raycast/api";
import { AgentItem } from "./components/AgentItem.tsx";
import { MissingList } from "./components/Missing.tsx";
import { act, actInPlace, STAY_AWAKE_CHOICES } from "./lib/actions.ts";
import { countLine, groupAgents, headline, heatText, lidText, stayAwakeText } from "./lib/format.ts";
import { useLidrun } from "./lib/useLidrun.ts";
import type { Agent, Status } from "./lib/types.ts";
import Settings from "./settings.tsx";
import StayAwake from "./stay-awake.tsx";

const tagOn = (on: boolean, text: string) => ({ tag: { value: text, color: on ? Color.Green : Color.SecondaryText } });

export default function Command() {
  const { bin, status, agents, refresh, error } = useLidrun();
  if (error && !status.data) return <MissingList error={error} />;
  const s = status.data;
  const list = agents.data ?? [];

  const common = (
    <ActionPanel.Section>
      <Action
        title="Open Lidrun Settings"
        icon={Icon.Gear}
        shortcut={Keyboard.Shortcut.Common.Open}
        onAction={() => open("lidrun://settings")}
      />
      <Action.Push
        title="Quick Settings"
        icon={Icon.Switch}
        shortcut={Keyboard.Shortcut.Common.Save}
        target={<Settings />}
      />
      <Action
        title="Sleep Now"
        icon={Icon.Moon}
        shortcut={Keyboard.Shortcut.Common.Duplicate}
        onAction={() => act(bin, ["sleep"], "Putting your Mac to sleep")}
      />
      <Action
        title="Refresh"
        icon={Icon.ArrowClockwise}
        shortcut={Keyboard.Shortcut.Common.Refresh}
        onAction={refresh}
      />
    </ActionPanel.Section>
  );

  return (
    <List isLoading={status.isLoading || agents.isLoading} searchBarPlaceholder="Search agents and settings">
      {s ? <Controls s={s} agents={list} bin={bin} refresh={refresh} common={common} /> : null}
      {s ? <Power s={s} common={common} /> : null}
      {groupAgents(list).map((g) => (
        <List.Section key={g.status} title={`Agents: ${g.title}`} subtitle={String(g.agents.length)}>
          {g.agents.map((a) => (
            <AgentItem key={a.id} agent={a} bin={bin} onChange={refresh} extraActions={common} />
          ))}
        </List.Section>
      ))}
      {s && list.length === 0 ? (
        <List.Section title="Agents">
          <List.Item icon={Icon.Terminal} title="No agents yet" subtitle="Start Claude Code or Codex in any terminal" />
        </List.Section>
      ) : null}
      {list.length > 0 ? <List.Section title={countLine(list)} /> : null}
    </List>
  );
}

function Controls(props: { s: Status; agents: Agent[]; bin?: string; refresh: () => void; common: React.ReactNode }) {
  const { s, bin, refresh, common } = props;
  const head = headline(s, props.agents);
  const holding = s.config.enabled && s.plan.preventIdleSleep && !s.plan.blockedBy;
  const awake = stayAwakeText(s);
  const lid = lidText(s);
  return (
    <List.Section title="Lidrun">
      <List.Item
        icon={{
          source: Icon.Power,
          tintColor: !s.config.enabled ? Color.SecondaryText : holding ? Color.Green : Color.Blue,
        }}
        title={head.title}
        subtitle={head.detail}
        accessories={[tagOn(s.config.enabled, s.config.enabled ? "On" : "Off")]}
        keywords={["on", "off", "toggle", "enable", "disable"]}
        actions={
          <ActionPanel>
            <Action
              title={s.config.enabled ? "Turn Lidrun off" : "Turn Lidrun on"}
              icon={Icon.Power}
              onAction={() =>
                actInPlace(
                  bin,
                  [s.config.enabled ? "off" : "on"],
                  s.config.enabled ? "lidrun is off" : "lidrun is on",
                  refresh,
                )
              }
            />
            {common}
          </ActionPanel>
        }
      />
      <List.Item
        icon={{ source: Icon.Desktop, tintColor: lid === "Keeps running" ? Color.Green : Color.SecondaryText }}
        title="Lid Closed"
        subtitle={
          lid === "Needs the helper" ? "Install the helper in Lidrun Settings" : "What happens when you close the lid"
        }
        accessories={[tagOn(lid === "Keeps running", lid)]}
        keywords={["lid", "close", "helper", "clamshell"]}
        actions={
          <ActionPanel>
            {lid === "Needs the helper" ? (
              <Action
                title="Install the Helper in Lidrun"
                icon={Icon.Download}
                onAction={() => open("lidrun://settings")}
              />
            ) : null}
            <Action
              title={s.config.lidClosedMode ? "Let the Mac Sleep When Closed" : "Keep Running When Closed"}
              icon={Icon.Switch}
              onAction={() =>
                actInPlace(
                  bin,
                  ["lid", s.config.lidClosedMode ? "off" : "on"],
                  s.config.lidClosedMode
                    ? "The Mac sleeps when you close the lid"
                    : "Agents keep running with the lid closed",
                  refresh,
                )
              }
            />
            {common}
          </ActionPanel>
        }
      />
      <List.Item
        icon={{ source: Icon.Mug, tintColor: awake !== "Off" ? Color.Green : Color.SecondaryText }}
        title="Stay Awake"
        subtitle={s.config.keepScreenOn ? "Agents or not, screen too" : "Agents or not, like caffeinate"}
        accessories={[tagOn(awake !== "Off", awake)]}
        keywords={["caffeinate", "awake", "amphetamine"]}
        actions={
          <ActionPanel>
            <Action.Push title="Choose How Long" icon={Icon.Clock} target={<StayAwake />} />
            <ActionPanel.Section title="Stay Awake">
              {STAY_AWAKE_CHOICES.map((c) => (
                <Action
                  key={c.arg}
                  title={c.title}
                  icon={Icon.Mug}
                  onAction={() => actInPlace(bin, ["stay-awake", c.arg], c.hud, refresh)}
                />
              ))}
              {awake !== "Off" ? (
                <Action
                  title="Turn off"
                  icon={Icon.Moon}
                  onAction={() => actInPlace(bin, ["stay-awake", "off"], "Stay awake is off", refresh)}
                />
              ) : null}
            </ActionPanel.Section>
            {common}
          </ActionPanel>
        }
      />
    </List.Section>
  );
}

function Power(props: { s: Status; common: React.ReactNode }) {
  const { s, common } = props;
  const pct = s.snapshot.batteryPercent;
  const low = pct !== undefined && pct <= s.config.batteryFloorPercent + 10;
  const hot = s.snapshot.thermal === "serious" || s.snapshot.thermal === "critical";
  const actions = <ActionPanel>{common}</ActionPanel>;
  return (
    <List.Section title="Power">
      {pct !== undefined ? (
        <List.Item
          icon={{
            source: s.snapshot.onBattery ? Icon.Battery : Icon.BatteryCharging,
            tintColor: low ? Color.Orange : Color.Green,
          }}
          title="Battery"
          accessories={[{ text: `${pct}%${s.snapshot.onBattery ? "" : ", plugged in"}` }]}
          actions={actions}
        />
      ) : null}
      <List.Item
        icon={{ source: Icon.Temperature, tintColor: hot ? Color.Orange : Color.Green }}
        title="Heat"
        accessories={[{ text: heatText(s.snapshot.thermal) }]}
        actions={actions}
      />
      <List.Item
        icon={{ source: Icon.Moon, tintColor: Color.SecondaryText }}
        title="Sleeps At"
        accessories={[{ text: `${s.config.batteryFloorPercent}% battery` }]}
        actions={actions}
      />
    </List.Section>
  );
}
