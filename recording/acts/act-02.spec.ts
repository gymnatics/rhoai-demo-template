import { test, hold, openTerminal, isRecording } from '@gymnatics/rhoai-demo-kit/recorder';

// Terminal act: a presenter shell in ttyd, driven like a person. Runs only when recording.
test.skip(!isRecording(), 'set DEMO_RECORD=1 (or run: npm run record) to record');

test('act-02', async ({ page, step }) => {
  // cwd is the repo root so recording/term.rc and scripts/ resolve. The kit reserves the caption
  // strip at the bottom, so typed text never sits under a caption.
  const term = await openTerminal(page, { rcFile: `${process.cwd()}/recording/term.rc`, cwd: process.cwd() });
  try {
    await step('p1-status');
    await term.run('./deploy.sh status', { readMs: 4000 });

    await step('long-wait');
    term.fastForward(8);                      // a long wait is sped up, not cut
    await term.run('sleep 20', { timeoutMs: 120_000, readMs: 0 });
    term.normalSpeed();

    await step('back-to-normal');
    await hold(3000);
  } finally {
    term.stop();
  }
});
