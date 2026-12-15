import { Action, ActionPanel, Icon, List, openExtensionPreferences } from "@raycast/api";

/** Shown when the lidrun CLI or its background service can't be reached. */
export function Missing(props: { error: Error }) {
  const notInstalled = /isn't installed/.test(props.error.message);
  if (/0\.4 or newer/.test(props.error.message)) {
    return (
      <List.EmptyView
        icon={Icon.Download}
        title="Update Lidrun"
        description={props.error.message}
        actions={
          <ActionPanel>
            <Action.OpenInBrowser title="Get the Latest Lidrun" url="https://github.com/alialfredji/lidrun#install" />
          </ActionPanel>
        }
      />
    );
  }
  return (
    <List.EmptyView
      icon={Icon.Moon}
      title={notInstalled ? "Lidrun isn't installed" : "Lidrun isn't running"}
      description={
        notInstalled
          ? "Install the Lidrun app, then open it once."
          : "Open the Lidrun app once to start its background service."
      }
      actions={
        <ActionPanel>
          {notInstalled ? (
            <Action.OpenInBrowser title="Get Lidrun" url="https://github.com/alialfredji/lidrun#install" />
          ) : (
            <Action.Open title="Open Lidrun" target="/Applications/Lidrun.app" />
          )}
          <Action title="Set CLI Path" icon={Icon.Gear} onAction={openExtensionPreferences} />
        </ActionPanel>
      }
    />
  );
}

export function MissingList(props: { error: Error }) {
  return (
    <List>
      <Missing error={props.error} />
    </List>
  );
}
