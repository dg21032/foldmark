import { defineConfig } from "@playwright/test";
import { existsSync } from "node:fs";

// Use a preinstalled Chromium when there is one; CI installs Playwright's own.
const preinstalled = "/opt/pw-browsers/chromium";

export default defineConfig({
  testDir: "test",
  forbidOnly: !!process.env.CI,
  reporter: "line",
  use: {
    viewport: { width: 390, height: 700 },
    launchOptions: existsSync(preinstalled) ? { executablePath: preinstalled } : {},
  },
});
