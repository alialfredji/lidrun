import { Action, ActionPanel, Color, Icon, List } from "@raycast/api";
import { MissingList } from "./components/Missing.tsx";
import { act, STAY_AWAKE_CHOICES } from "./lib/actions.ts";
import { stayAwakeText } from "./lib/format.ts";
import { useLidrun } from "./lib/useLidrun.ts";

export default function Command() {
  const { bin, status, refresh, error } = useLidrun({ status: true, agents: false });
  if (error && !status.data) return <MissingList error={error} />;
  const s = status.data;
  const on = !!s && stayAwakeText(s) !== "Off";
  const screen = s?.config.keepScreenOn ?? false;
  return (
    <List isLoading={status.isLoading} navigationTitle={s ? `Stay Awake: ${stayAwakeText(s)}` : "Stay Awake"}>
      <List.Section title="Keep the Mac awake, agents or not">
        {STAY_AWAKE_CHOICES.map((c) => (
          <List.Item
            key={c.arg}
            icon={{ source: c.arg === "always" ? Icon.Mug : Icon.Clock, tintColor: Color.Green }}
            title={c.title}
            actions={
              <ActionPanel>
                <Action
                  title={`Stay Awake ${c.title}`}
                  icon={Icon.Mug}
                  onAction={() => act(bin, ["stay-awake", c.arg], c.hud)}
                />
              </ActionPanel>
            }
          />
        ))}
      </List.Section>
      <List.Section title="Options">
        {on ? (
          <List.Item
            icon={{ source: Icon.Moon, tintColor: Color.SecondaryText }}
            title="Turn Off"
            subtitle={s ? stayAwakeText(s) : undefined}
            actions={
              <ActionPanel>
                <Action
                  title="Turn Stay Awake off"
                  icon={Icon.Moon}
                  onAction={() => act(bin, ["stay-awake", "off"], "Stay awake is off")}
                />
              </ActionPanel>
            }
          />
        ) : null}
        <List.Item
          icon={{ source: Icon.Monitor, tintColor: screen ? Color.Green : Color.SecondaryText }}
          title="Keep the Screen On Too"
          subtitle="Like caffeinate -d"
          accessories={[{ tag: { value: screen ? "On" : "Off", color: screen ? Color.Green : Color.SecondaryText } }]}
          actions={
            <ActionPanel>
              <Action
                title={screen ? "Let the Screen Sleep" : "Keep the Screen on"}
                icon={Icon.Monitor}
                onAction={() =>
                  act(
                    bin,
                    ["config", "set", "keepScreenOn", screen ? "off" : "on"],
                    screen ? "The screen can sleep" : "The screen stays on while Stay awake is on",
                    refresh,
                  )
                }
              />
            </ActionPanel>
          }
        />
      </List.Section>
    </List>
  );
}
