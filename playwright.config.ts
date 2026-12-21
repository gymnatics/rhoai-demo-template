import { defineConfig } from '@playwright/test';

// Video comes from the rhoai-demo-kit recorder fixture (recordVideo into recording/out/raw).
// outputDir must NOT be recording/out/raw: Playwright wipes its outputDir at the start of
// every run, which would delete the raw act videos. The kit fixture throws on that overlap.
export default defineConfig({
  testDir: './recording/acts',
  outputDir: './recording/out/pw-results',
  timeout: 15 * 60 * 1000,
  workers: 1,
  reporter: 'list',
  use: {
    viewport: { width: 1920, height: 1080 },
    deviceScaleFactor: 1,
    ignoreHTTPSErrors: true,
    video: 'off',
  },
});
