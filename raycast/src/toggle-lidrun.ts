import { showHUD } from "@raycast/api";
import { showFailureToast } from "@raycast/utils";
import { getStatus, run } from "./lib/cli.ts";
import { lidrunBin } from "./lib/prefs.ts";

export default async function Command() {
  const bin = lidrunBin();
  try {
    const s = await getStatus(bin);
    const turnOn = !s.config.enabled;
    await run(bin, [turnOn ? "on" : "off"]);
    await showHUD(
      turnOn ? "lidrun is on: your Mac stays awake while agents work" : "lidrun is off: your Mac sleeps as usual",
    );
  } catch (e) {
    await showFailureToast(e, { title: "Couldn't change lidrun" });
  }
}
