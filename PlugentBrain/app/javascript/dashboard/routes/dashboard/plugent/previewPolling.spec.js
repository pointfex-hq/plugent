import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { pollPreviewTurn, PREVIEW_MAX_POLLS } from './previewPolling';

describe('preview polling', () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it('accepts a worker result beyond the former 24-second cutoff', async () => {
    const readTurn = vi.fn().mockImplementation(() => ({
      turn_id: 'turn',
      status: readTurn.mock.calls.length >= 50 ? 'completed' : 'running',
    }));
    const pending = pollPreviewTurn(
      { turn_id: 'turn', status: 'queued' },
      { readTurn, isCurrent: () => true }
    );

    await vi.advanceTimersByTimeAsync(25_000);
    expect(await pending).toMatchObject({ status: 'completed' });
    expect(readTurn).toHaveBeenCalledTimes(50);
  });

  it('stops after reset without fetching or displaying another turn', async () => {
    let current = true;
    const readTurn = vi.fn();
    const pending = pollPreviewTurn(
      { turn_id: 'turn', status: 'queued' },
      { readTurn, isCurrent: () => current }
    );
    current = false;
    await vi.advanceTimersByTimeAsync(500);

    expect(await pending).toBeNull();
    expect(readTurn).not.toHaveBeenCalled();
  });

  it('bounds polling when the worker never completes', async () => {
    const queued = { turn_id: 'turn', status: 'queued' };
    const readTurn = vi.fn().mockResolvedValue(queued);
    const pending = pollPreviewTurn(queued, {
      readTurn,
      isCurrent: () => true,
    });
    await vi.advanceTimersByTimeAsync(PREVIEW_MAX_POLLS * 500);

    expect(await pending).toEqual(queued);
    expect(readTurn).toHaveBeenCalledTimes(PREVIEW_MAX_POLLS);
  });

  it('returns a failed turn immediately', async () => {
    const failed = { turn_id: 'turn', status: 'failed' };
    const readTurn = vi.fn();

    expect(
      await pollPreviewTurn(failed, { readTurn, isCurrent: () => true })
    ).toEqual(failed);
    expect(readTurn).not.toHaveBeenCalled();
  });
});
