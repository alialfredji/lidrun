import { Action, ActionPanel, Form, Icon, open, popToRoot, showHUD, showToast, Toast, Keyboard } from "@raycast/api";
import { useState } from "react";
import { MissingList } from "./components/Missing.tsx";
import { run } from "./lib/cli.ts";
import { useLidrun } from "./lib/useLidrun.ts";
import type { Config } from "./lib/types.ts";

type Field = { key: keyof Config; title: string; info: string; choices: number[]; label: (n: number) => string };

const min = (n: number) => (n === 0 ? "Not at all" : n < 60 ? `${n} min` : `${n / 60} hour${n === 60 ? "" : "s"}`);

const NUMBERS: Field[] = [
  {
    key: "batteryFloorPercent",
    title: "Sleep at Battery",
    info: "Below this, lidrun lets the Mac sleep, on charger or battery.",
    choices: [10, 15, 20, 25, 30, 40, 50],
    label: (n) => `${n}%`,
  },
  {
    key: "hotMinutes",
    title: "Hot For",
    info: "How long the Mac may stay at the heat limit before lidrun lets it sleep.",
    choices: [0, 2, 5, 10, 15, 30],
    label: (n) => (n === 0 ? "Sleep at once" : `${n} min`),
  },
  {
    key: "waitingGraceMinutes",
    title: "Stay Awake When an Agent Needs You",
    info: "Keep the Mac awake this long while an agent waits for your OK.",
    choices: [0, 2, 5, 10, 15, 30, 60],
    label: min,
  },
  {
    key: "staleMinutes",
    title: "Quiet Agent Counts as Done After",
    info: "An agent that sends nothing for this long no longer keeps the Mac awake.",
    choices: [5, 10, 15, 30, 60],
    label: min,
  },
  {
    key: "staleInFlightMinutes",
    title: "Long Command Counts as Done After",
    info: "Same, while a command (a build, tests) is still running.",
    choices: [15, 30, 45, 60, 120, 240],
    label: min,
  },
];

export default function Command() {
  const { bin, status, error } = useLidrun({ status: true, agents: false });
  if (error && !status.data) return <MissingList error={error} />;
  if (!status.data) return <Form isLoading />;
  return <SettingsForm bin={bin} config={status.data.config} helperInstalled={status.data.helper.installed} />;
}

function SettingsForm(props: { bin?: string; config: Config; helperInstalled: boolean }) {
  const c = props.config;
  const [saving, setSaving] = useState(false);

  async function save(v: Record<string, unknown>) {
    const changes: [string, string][] = [];
    const bool = (k: keyof Config) => {
      if (v[k] !== c[k]) changes.push([k, v[k] ? "on" : "off"]);
    };
    bool("enabled");
    bool("lidClosedMode");
    bool("keepScreenOn");
    if (v.maxThermal !== c.maxThermal) changes.push(["maxThermal", String(v.maxThermal)]);
    for (const f of NUMBERS) if (Number(v[f.key]) !== c[f.key]) changes.push([f.key, String(v[f.key])]);
    if (changes.length === 0) {
      await popToRoot();
      return;
    }
    setSaving(true);
    try {
      for (const [k, val] of changes) await run(props.bin, ["config", "set", k, val]);
      await showHUD(`Saved ${changes.length} setting${changes.length === 1 ? "" : "s"}`);
      await popToRoot();
    } catch (e) {
      setSaving(false);
      await showToast({ style: Toast.Style.Failure, title: "Couldn't save", message: String(e) });
    }
  }

  return (
    <Form
      isLoading={saving}
      navigationTitle="Lidrun Settings"
      actions={
        <ActionPanel>
          <Action.SubmitForm title="Save Settings" icon={Icon.Check} onSubmit={save} />
          <Action
            title="Open Full Settings in Lidrun"
            icon={Icon.AppWindow}
            shortcut={Keyboard.Shortcut.Common.Open}
            onAction={() => open("lidrun://settings")}
          />
        </ActionPanel>
      }
    >
      <Form.Checkbox
        id="enabled"
        label="Keep the Mac awake while agents work"
        title="Lidrun"
        defaultValue={c.enabled}
      />
      <Form.Checkbox
        id="lidClosedMode"
        title="Lid Closed"
        label="Keep running with the lid closed"
        defaultValue={c.lidClosedMode}
        info={
          props.helperInstalled
            ? "Uses the lid-closed helper."
            : "Needs the lid-closed helper. Install it in the Lidrun app: Settings, General."
        }
      />
      <Form.Checkbox
        id="keepScreenOn"
        title="Stay Awake"
        label="Keep the screen on too"
        defaultValue={c.keepScreenOn}
        info="Only while Stay awake is on. Like caffeinate -d."
      />
      <Form.Separator />
      <Form.Dropdown
        id="maxThermal"
        title="Heat Limit"
        defaultValue={c.maxThermal}
        info="When the Mac gets this hot, lidrun lets it sleep."
      >
        <Form.Dropdown.Item value="fair" title="Warm" />
        <Form.Dropdown.Item value="serious" title="Hot (recommended)" />
        <Form.Dropdown.Item value="critical" title="Too hot" />
      </Form.Dropdown>
      {NUMBERS.map((f) => {
        const current = c[f.key] as number;
        const choices = f.choices.includes(current) ? f.choices : [...f.choices, current].sort((a, b) => a - b);
        return (
          <Form.Dropdown key={f.key} id={f.key} title={f.title} info={f.info} defaultValue={String(current)}>
            {choices.map((n) => (
              <Form.Dropdown.Item key={n} value={String(n)} title={f.label(n)} />
            ))}
          </Form.Dropdown>
        );
      })}
    </Form>
  );
}
