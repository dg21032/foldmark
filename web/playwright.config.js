import { defineConfig } from "@playwright/test";
import { existsSync } from "node:fs";

// Use a preinstalled Chromium when there is one; CI installs Playwright's own.
const preinstalled = "/opt/pw-browsers/chromium";

export default defineConfig({
  testDir: "test",
  forbidOnly: !!process.env.CI,
  reporter: "line",
  use: { viewport: { width: 390, height: 700 } },
  projects: [
    { name: "chromium", use: { browserName: "chromium", launchOptions: existsSync(preinstalled) ? { executablePath: preinstalled } : {} } },
    // Safari's engine, which is what the app uses. Runs in CI.
    ...(process.env.CI ? [{ name: "webkit", use: { browserName: "webkit" } }] : []),
  ],
});
