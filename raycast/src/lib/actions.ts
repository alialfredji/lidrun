import { showHUD, showToast, Toast } from "@raycast/api";
import { run } from "./cli.ts";

export const STAY_AWAKE_CHOICES: { title: string; arg: string; hud: string }[] = [
  { title: "For 1 Hour", arg: "60", hud: "Staying awake for 1 hour" },
  { title: "For 3 Hours", arg: "180", hud: "Staying awake for 3 hours" },
  { title: "For 8 Hours", arg: "480", hud: "Staying awake for 8 hours" },
  { title: "Until I Turn It Off", arg: "always", hud: "Staying awake until you turn it off" },
];

/** Runs a lidrun command, shows a short message, and reports failures as a toast. */
export async function act(bin: string | undefined, args: string[], hud: string, after?: () => void) {
  try {
    await run(bin, args);
    await showHUD(hud);
    after?.();
  } catch (e) {
    await showToast({ style: Toast.Style.Failure, title: "lidrun couldn't do that", message: String(e) });
  }
}

/** Same, but keeps Raycast open (for toggles inside a list). */
export async function actInPlace(bin: string | undefined, args: string[], done: string, after?: () => void) {
  const t = await showToast({ style: Toast.Style.Animated, title: "Working…" });
  try {
    await run(bin, args);
    t.style = Toast.Style.Success;
    t.title = done;
    after?.();
  } catch (e) {
    t.style = Toast.Style.Failure;
    t.title = "lidrun couldn't do that";
    t.message = String(e);
  }
}
