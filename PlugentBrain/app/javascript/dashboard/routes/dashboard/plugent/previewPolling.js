export const PREVIEW_POLL_INTERVAL_MS = 500;
// Allow the queue window plus a full model turn and a small network margin.
export const PREVIEW_MAX_POLLS = 260;

export async function pollPreviewTurn(
  turn,
  { readTurn, isCurrent, remaining = PREVIEW_MAX_POLLS }
) {
  if (!isCurrent()) return null;
  if (['completed', 'failed', 'cancelled', 'superseded'].includes(turn.status) || remaining === 0) {
    return turn;
  }

  await new Promise(resolve => {
    setTimeout(resolve, PREVIEW_POLL_INTERVAL_MS);
  });
  if (!isCurrent()) return null;

  const next = await readTurn(turn.turn_id);
  return pollPreviewTurn(next, {
    readTurn,
    isCurrent,
    remaining: remaining - 1,
  });
}
