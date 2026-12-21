import { test, expect, hold, softHighlight, isRecording } from '@gymnatics/rhoai-demo-kit/recorder';

// Browser act. Runs only when recording (rdk record sets DEMO_RECORD=1); `playwright test --list`
// still lists it in CI. Run `npx rdk snap <url>` first and take selectors from the saved
// *.aria.yml, not from memory. Step ids must match the storyboard.
test.skip(!isRecording(), 'set DEMO_RECORD=1 (or run: npm run record) to record');

test('act-01', async ({ page, step }) => {
  await page.setContent('<h1>example-demo</h1>');   // replace with page.goto(<dashboard URL>)
  await step('open-dashboard');
  await softHighlight(page, page.locator('h1'), 'Example demo');
  await hold(2500);

  await step('show-result');
  await expect(page.locator('h1')).toHaveText('example-demo');
  await hold(2500);
});
