import { getPreferenceValues } from "@raycast/api";
import { findLidrun } from "./cli.ts";

export function lidrunBin(): string | undefined {
  const { lidrunPath } = getPreferenceValues<{ lidrunPath?: string }>();
  return findLidrun(lidrunPath);
}
