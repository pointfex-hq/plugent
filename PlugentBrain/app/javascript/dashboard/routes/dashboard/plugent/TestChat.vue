<script setup>
import { computed, nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePlugentLocale } from './usePlugentLocale';
import {
  createWorkspaceRecord,
  deleteWorkspaceRecord,
  getWorkspace,
  updateWorkspace,
} from './workspaceApi';
import TestChatQuote from './TestChatQuote.vue';
import TestChatHandoff from './TestChatHandoff.vue';
import TestChatTracePanel from './TestChatTracePanel.vue';
import {
  parseReplyBlocks,
  SHOWCASE_QUICK_PROMPTS,
} from './testChatFormat';
import Button from 'dashboard/components-next/button/Button.vue';
import { workspaceFieldClass } from './workspaceStyles';
import { pollPreviewTurn } from './previewPolling';

const { accountId } = useAccount();
const { isAdmin } = useAdmin();
const { t, locale } = usePlugentLocale();
const path = 'test_chat/turns';
const text = ref('');
const turns = ref([]);
const pending = ref(false);
const cancelled = ref(false);
const quoteCheck = ref('');
const quoteTurn = ref(null);

function blockQuote(turn) {
  quoteCheck.value = 'quoteBlocked';
  Object.assign(turn, {
    quote_preview: {
      state: 'blocked',
      expires_at: turn.quote_preview.expires_at,
    },
    reply_text: null,
    publication_version: null,
    sources: [],
    trace: null,
  });
}

function retryDelay(turn) {
  const events = turn.trace?.events;
  if (!Array.isArray(events)) return null;
  const delay = events.findLast(
    event => event?.type === 'provider_error' && event.http_status === 429
  )?.retry_after_seconds;
  return Number.isSafeInteger(delay) && delay > 0 ? delay : null;
}

const showTracePanel = ref(true);
const selectedTurnIndex = ref(0);
const expandedTurnIds = ref({});
const turnRefs = new Map();
const chatScrollEl = ref(null);
const composerInput = ref(null);
const isScrolledUp = ref(false);

const activeTurn = computed(() => {
  if (!turns.value.length) return null;
  const idx = Math.min(
    Math.max(selectedTurnIndex.value, 0),
    turns.value.length - 1
  );
  return turns.value[idx];
});

const latestTurn = computed(() =>
  turns.value.length ? turns.value[turns.value.length - 1] : null
);

function setTurnRef(index, el) {
  if (el) turnRefs.set(index, el);
  else turnRefs.delete(index);
}

function selectTurn(index, options = {}) {
  if (!turns.value.length) return;
  const bounded = Math.min(Math.max(index, 0), turns.value.length - 1);
  selectedTurnIndex.value = bounded;
  if (options.scroll) {
    nextTick(() => {
      turnRefs
        .get(bounded)
        ?.scrollIntoView?.({ behavior: 'smooth', block: 'center' });
    });
  }
}

function toggleDetails(turnId) {
  expandedTurnIds.value = {
    ...expandedTurnIds.value,
    [turnId]: !expandedTurnIds.value[turnId],
  };
}

function isDetailsOpen(turnId) {
  return Boolean(expandedTurnIds.value[turnId]);
}

function handleChatScroll() {
  const el = chatScrollEl.value;
  if (!el) return;
  isScrolledUp.value = el.scrollHeight - el.scrollTop - el.clientHeight > 120;
}

function askNext() {
  nextTick(() => {
    latest.value?.scrollIntoView?.({ behavior: 'smooth', block: 'end' });
    isScrolledUp.value = false;
    composerInput.value?.focus?.();
  });
}

const activeModel = computed(
  () => latestTurn.value?.trace?.model || usage.value?.model || ''
);

const isFreeTier = computed(() => {
  if (activeModel.value.endsWith(':free')) return true;
  if (usage.value && usage.value.model_reserved_micro_bdt === 0) return true;
  return false;
});

const costTierLabel = computed(() => {
  if (isFreeTier.value) {
    const tier =
      locale.value === 'bn' ? 'ফ্রি টিয়ার (৳0)' : 'Free tier (৳0)';
    return activeModel.value ? `${activeModel.value} · ${tier}` : tier;
  }
  if (usage.value) {
    const used = currency(usage.value.model_reserved_micro_bdt);
    const limit = currency(usage.value.model_limit_micro_bdt);
    return locale.value === 'bn'
      ? `${used} / ${limit} আজ`
      : `${used} / ${limit} today`;
  }
  return '';
});

const snapshotVersion = computed(() => {
  const withPub = turns.value.findLast(turn =>
    Number.isInteger(turn.publication_version)
  );
  return withPub?.publication_version ?? null;
});

const sessionMetricsLabel = computed(() => {
  const count = turns.value.length;
  if (!count) {
    return locale.value === 'bn'
      ? 'টেস্ট মেসেজের জন্য প্রস্তুত'
      : 'Ready for test messages';
  }
  const durations = turns.value
    .map(turn => turn.trace?.duration_ms)
    .filter(ms => Number.isFinite(ms) && ms >= 0);
  const avgSec = durations.length
    ? (durations.reduce((sum, ms) => sum + ms, 0) / durations.length / 1000).toFixed(1)
    : null;
  const totalCached = turns.value.reduce((sum, turn) => {
    const cached =
      turn.trace?.usage?.cached_input_tokens ??
      turn.trace?.cached_input_tokens;
    return sum + (Number.isFinite(cached) && cached > 0 ? cached : 0);
  }, 0);
  const parts = [
    locale.value === 'bn'
      ? `${count} টার্ন`
      : `${count} ${count === 1 ? 'turn' : 'turns'}`,
  ];
  if (avgSec !== null) {
    parts.push(
      locale.value === 'bn' ? `গড় ${avgSec}s` : `Avg ${avgSec}s`
    );
  }
  if (totalCached > 0) {
    const cachedK = (totalCached / 1000).toFixed(1);
    parts.push(
      locale.value === 'bn'
        ? `${cachedK}k ক্যাশড টোকেন`
        : `${cachedK}k cached`
    );
  }
  return parts.join(' · ');
});

const rateLimitTooltip = computed(() =>
  usage.value?.preview_turns_per_minute
    ? t('PLUGENT_TEST_CHAT.previewPace', {
        limit: usage.value.preview_turns_per_minute,
      })
    : undefined
);

function hasCalculatorCall(turn) {
  return toolEvents(turn.trace || {}).some(
    event => event.tool === 'calculate_quote'
  );
}

function turnMetaStrip(turn) {
  const parts = [];
  if (Number.isInteger(turn.publication_version)) {
    parts.push(`Pub #${turn.publication_version}`);
  }
  if (turn.trace) {
    if (Number.isSafeInteger(turn.trace.rounds) && turn.trace.rounds > 0) {
      parts.push(
        `${turn.trace.rounds} ${turn.trace.rounds === 1 ? 'round' : 'rounds'}`
      );
    }
    if (
      Number.isSafeInteger(turn.trace.tool_calls) &&
      turn.trace.tool_calls > 0
    ) {
      parts.push(
        `${turn.trace.tool_calls} ${
          turn.trace.tool_calls === 1 ? 'tool' : 'tools'
        }`
      );
    }
    if (Number.isFinite(turn.trace.duration_ms) && turn.trace.duration_ms >= 0) {
      parts.push(`${(turn.trace.duration_ms / 1000).toFixed(2)}s`);
    }
  }
  if (turn.outcome === 'safe_fallback') {
    parts.push(t('PLUGENT_TEST_CHAT.fallbackLabel'));
  } else if (turn.reason_code === 'agentic_model_text') {
    parts.push(locale.value === 'bn' ? 'শুধু-পঠনযোগ্য' : 'Read-only');
  } else if (turn.trace && !turn.trace.provider) {
    parts.push(t('PLUGENT_TEST_CHAT.localLabel'));
  }
  return parts.join(' · ');
}

const quickPromptLabel = prompt =>
  locale.value === 'bn' ? prompt.labelBn : prompt.labelEn;
function useQuickPrompt(prompt) {
  if (pending.value || activeRequest.value || !canPreview.value) return;
  text.value = prompt.text;
  nextTick(() => composerInput.value?.focus?.());
}

function turnNotice(turn) {
  if (turn.outcome === 'suppressed') {
    if (turn.reason_code === 'waiting_for_human') return 'waitingHuman';
    if (turn.reason_code === 'assistant_disabled') return 'disabledTurn';
    return 'staleTurn';
  }
  if (['provider_quota', 'provider_rate_limited'].includes(turn.reason_code))
    return retryDelay(turn) ? 'providerWait' : 'providerLimited';
  if (turn.reason_code === 'output_truncated') return 'outputTruncated';
  if (turn.reason_code === 'quote_clarification') return 'quoteClarification';
  if (turn.reason_code === 'stale_evidence') return 'staleTurn';
  if (turn.trace?.unresolved_count > 0) return 'traceUnresolved';
  return null;
}
const resumedHandoff = ref(null);
const resuming = ref(false);
const resumableHandoff = computed(() => {
  const handoff = turns.value.findLast(
    turn => turn.outcome === 'would_handoff'
  );
  return handoff?.turn_id === resumedHandoff.value ? null : handoff;
});
const error = ref('');
const settingsError = ref('');
const previewMode = ref('');
const settingsLoaded = ref(false);
const savingSettings = ref(false);
const settingsRevision = ref(0);
const activeRequest = ref(null);
const cancelling = ref(false);
const requestTimeout = 15000;
const latest = ref(null);
const assistantEnabled = ref(false);
const previewReason = ref('');
const canPreview = computed(
  () =>
    settingsLoaded.value &&
    !savingSettings.value &&
    assistantEnabled.value &&
    !previewReason.value
);
const usage = ref(null);
const usageUnavailable = ref(false);
let session = null;
let generation = 0;
let settingsScope = 0;
let controller;

async function resumeAssistant() {
  const id = resumableHandoff.value?.turn_id;
  if (!id || !session || resuming.value || pending.value) return;

  const version = generation;
  resuming.value = true;
  error.value = '';
  try {
    await createWorkspaceRecord(accountId.value, 'test_chat/resume', {
      preview_session_id: session,
      handoff_turn_id: id,
    });
    if (version === generation) resumedHandoff.value = id;
  } catch {
    if (version === generation)
      error.value = t('PLUGENT_TEST_CHAT.resumeFailed');
  } finally {
    if (version === generation) resuming.value = false;
  }
}

function reset() {
  resumedHandoff.value = null;
  resuming.value = false;
  if (activeRequest.value && !cancelling.value) {
    const { shop, id } = activeRequest.value;
    deleteWorkspaceRecord(shop, `${path}/${id}`).catch(() => {});
  }
  generation += 1;
  controller?.abort();
  session = null;
  pending.value = false;
  text.value = '';
  turns.value = [];
  selectedTurnIndex.value = 0;
  expandedTurnIds.value = {};
  turnRefs.clear();
  isScrolledUp.value = false;
  cancelled.value = false;
  quoteTurn.value = null;
  quoteCheck.value = '';
  error.value = '';
  activeRequest.value = null;
  cancelling.value = false;
}

onBeforeUnmount(() => {
  settingsScope += 1;
  reset();
});

const policyNotice = computed(() => {
  if (previewReason.value === 'environment_disabled') {
    return t('PLUGENT_TEST_CHAT.environment_disabled');
  }
  if (previewReason.value === 'global_disabled') {
    return t('PLUGENT_TEST_CHAT.global_disabled');
  }
  return t('PLUGENT_TEST_CHAT.channel_disabled');
});

function applySettings({ data, meta }) {
  settingsRevision.value = data.revision ?? 0;
  assistantEnabled.value = data.assistant_enabled !== false;
  const policy = meta?.test_chat;
  previewMode.value = meta?.preview_mode === 'Agentic' ? 'Agentic' : '';
  previewReason.value = assistantEnabled.value ? '' : 'global_disabled';
  if (policy?.enabled === false) {
    previewReason.value = policy.reason || 'channel_disabled';
  }
  settingsLoaded.value = true;
}

function lostAccess(failure) {
  if (![401, 403].includes(failure.response?.status)) return false;
  reset();
  settingsScope += 1;
  savingSettings.value = false;
  settingsLoaded.value = false;
  assistantEnabled.value = false;
  previewReason.value = '';
  usage.value = null;
  settingsError.value = t('PLUGENT_TEST_CHAT.owner');
  return true;
}

async function loadSettings() {
  if (!isAdmin.value || !accountId.value) return;
  const shop = accountId.value;
  settingsScope += 1;
  const scope = settingsScope;
  settingsLoaded.value = false;
  try {
    const response = await getWorkspace(shop, 'settings');
    if (scope !== settingsScope) return;
    applySettings(response.data);
    settingsError.value = '';
  } catch (failure) {
    if (scope !== settingsScope || lostAccess(failure)) return;
    settingsError.value = t('PLUGENT_TEST_CHAT.settingsError');
  }
}

async function loadUsage() {
  if (!isAdmin.value || !accountId.value) return;
  const shop = accountId.value;
  const version = generation;
  try {
    const response = await getWorkspace(shop, 'test_chat/usage');
    if (version !== generation || shop !== accountId.value || !isAdmin.value)
      return;
    usage.value = response.data.data;
    usageUnavailable.value = false;
  } catch {
    if (version !== generation || shop !== accountId.value || !isAdmin.value)
      return;
    usage.value = null;
    usageUnavailable.value = true;
  }
}

async function toggleAssistant(event) {
  const nextValue = Boolean(event.target.checked);
  if (!settingsLoaded.value || savingSettings.value) return;
  const shop = accountId.value;
  const scope = settingsScope;
  const previous = assistantEnabled.value;
  savingSettings.value = true;
  settingsError.value = '';
  assistantEnabled.value = nextValue;
  try {
    const response = await updateWorkspace(shop, 'settings', {
      revision: settingsRevision.value,
      assistant_enabled: nextValue,
    });
    if (scope !== settingsScope) return;
    applySettings(response.data);
    if (previewReason.value) reset();
    loadUsage();
  } catch (failure) {
    if (scope !== settingsScope || lostAccess(failure)) return;
    if (failure.response?.status === 409) {
      savingSettings.value = false;
      await loadSettings();
      return;
    }
    assistantEnabled.value = previous;
    settingsError.value = t('PLUGENT_TEST_CHAT.settingsError');
  } finally {
    if (scope === settingsScope) savingSettings.value = false;
  }
}

watch(
  [accountId, isAdmin],
  () => {
    reset();
    settingsScope += 1;
    settingsLoaded.value = false;
    settingsRevision.value = 0;
    savingSettings.value = false;
    assistantEnabled.value = false;
    previewReason.value = '';
    usage.value = null;
    usageUnavailable.value = false;
    settingsError.value = '';
    loadSettings();
    loadUsage();
  },
  { immediate: true }
);

function currency(microBdt) {
  return new Intl.NumberFormat(locale.value === 'bn' ? 'bn-BD' : 'en-BD', {
    style: 'currency',
    currency: 'BDT',
    maximumFractionDigits: 2,
  }).format(microBdt / 1_000_000);
}

function toolEvents(trace) {
  if (!Array.isArray(trace.events)) return [];
  return trace.events.slice(0, 32).filter(event => event?.type === 'tool_call');
}

function calculatorNote(turn) {
  const last = toolEvents(turn.trace || {}).findLast(
    event => event.tool === 'calculate_quote'
  );
  if (!last) return t('PLUGENT_TEST_CHAT.calcNone');
  if (last.status === 'rejected') return t('PLUGENT_TEST_CHAT.calcFailed');
  if (last.calculation === 'complete' && last.status === 'ok')
    return t('PLUGENT_TEST_CHAT.calcComplete');
  if (last.calculation === 'conditional')
    return t('PLUGENT_TEST_CHAT.calcConditional');
  if (last.calculation === 'partial') return t('PLUGENT_TEST_CHAT.calcPartial');
  return t('PLUGENT_TEST_CHAT.calcFailed');
}

function roundEvents(trace) {
  if (!Array.isArray(trace.events)) return [];
  return trace.events
    .slice(0, 32)
    .filter(event => event?.type === 'model_round');
}

// Only translate known events. Never render provider output or rejected claims.
function traceNotes(turn) {
  const events = turn.trace.events;
  const notes = new Set();
  const recent = Array.isArray(events) ? events.slice(0, 32) : [];
  recent.forEach(event => {
    if (
      event?.type === 'tool_call' &&
      event.tool === 'search_catalogue' &&
      event.status === 'ok'
    ) {
      notes.add('traceDiscovery');
    }
    if (event?.coverage === 'partial') notes.add('tracePartial');
    if (['item', 'variant'].includes(event?.policy_scope))
      notes.add('traceScoped');
    if (event?.type === 'output_rejected') {
      if (event.reason === 'oversized') notes.add('traceOversized');
      else if (event.reason === 'empty') notes.add('traceEmpty');
      else if (event.reason === 'final_tool_request') notes.add('traceFinalTool');
      else notes.add('traceRejected');
    }
    if (event?.type === 'budget_rejected') notes.add('traceBlocked');
    if (event?.type !== 'provider_error') return;
    if (event.http_status === 429) notes.add('traceQuota');
    else if (event.failure_class === 'timeout') notes.add('traceTimeout');
    else if (event.provider_error_code === 'tool_use_failed')
      notes.add('traceToolFailure');
    else notes.add('traceProvider');
  });
  if (turn.trace.used_context === true) notes.add('traceContext');
  if (
    Number.isInteger(turn.trace.unresolved_count) &&
    turn.trace.unresolved_count > 0
  ) {
    notes.add('traceUnresolved');
  }
  if (turn.trace.usage_incomplete) notes.add('tracePartial');
  return [...notes];
}

function tokenCount(value) {
  return Number.isSafeInteger(value) && value >= 0 ? value : null;
}

// Distinguish missing usage from a reported zero.
function reportedLabel(value) {
  const count = tokenCount(value);
  return count === null ? t('PLUGENT_TEST_CHAT.cacheNotReported') : count;
}

const MATCH_LABELS = {
  exact: count => t('PLUGENT_TEST_CHAT.matchExact', { count }),
  keyword: count => t('PLUGENT_TEST_CHAT.matchKeyword', { count }),
  spelling: count => t('PLUGENT_TEST_CHAT.matchSpelling', { count }),
  meaning: count => t('PLUGENT_TEST_CHAT.matchMeaning', { count }),
};

// How a search found its results, as counts only. Absent for tools that are not searches.
function matchSummary(event) {
  const matches = event?.matches;
  if (!matches || typeof matches !== 'object') return '';
  const parts = Object.entries(MATCH_LABELS)
    .map(([kind, label]) => [label, tokenCount(matches[kind])])
    .filter(([, count]) => count)
    .map(([label, count]) => label(count));
  const list = parts.length
    ? parts.join(' · ')
    : t('PLUGENT_TEST_CHAT.matchNone');
  return t('PLUGENT_TEST_CHAT.traceMatches', { list });
}

function resolvedLines(event) {
  if (event.tool !== 'calculate_quote' || !Array.isArray(event.resolved_lines))
    return [];
  return event.resolved_lines.filter(
    line =>
      tokenCount(line?.item_id) &&
      tokenCount(line.quantity) &&
      (line.variant_id == null || tokenCount(line.variant_id))
  );
}

function formatTraceEvent(event) {
  const tools = [
    'list_catalogue_overview',
    'search_catalogue',
    'get_product_details',
    'get_delivery_fee',
    'search_shop_knowledge',
    'calculate_quote',
  ];
  const tool = tools.includes(event.tool) ? event.tool : '-';
  const status = ['ok', 'error', 'rejected'].includes(event.status)
    ? event.status
    : '-';
  const ms = Number.isSafeInteger(event.duration_ms) ? event.duration_ms : 0;
  const parts = [`${tool} (${status}) · ${ms}ms`];
  if (tokenCount(event.round) !== null) parts.push(`R${event.round}`);
  if (tokenCount(event.resolved_item_id))
    parts.push(
      t('PLUGENT_TEST_CHAT.traceItem', { id: event.resolved_item_id })
    );
  if (event.scan_complete === false)
    parts.push(t('PLUGENT_TEST_CHAT.scanPartial'));
  if (event.scan_complete === true)
    parts.push(t('PLUGENT_TEST_CHAT.scanComplete'));
  if (event.all_returned === false && event.scan_complete === true)
    parts.push(t('PLUGENT_TEST_CHAT.someOmitted'));
  if (event.all_returned === true)
    parts.push(t('PLUGENT_TEST_CHAT.allReturned'));
  return parts.join(' · ');
}

function clearDraft() {
  text.value = '';
}

async function cancelTurn() {
  if (!activeRequest.value || cancelling.value) return;
  const { shop, id } = activeRequest.value;
  generation += 1;
  const version = generation;
  controller?.abort();
  pending.value = false;
  cancelling.value = true;
  error.value = '';
  try {
    await deleteWorkspaceRecord(shop, `${path}/${id}`, undefined, {
      timeout: requestTimeout,
    });
    if (version !== generation) return;
    activeRequest.value = null;
    cancelled.value = true;
    clearDraft();
    loadUsage();
  } catch (failure) {
    if (version !== generation || lostAccess(failure)) return;
    error.value = t('PLUGENT_TEST_CHAT.cancelFailed');
  } finally {
    if (version === generation) cancelling.value = false;
  }
}

function handleTurnError(failure) {
  if (lostAccess(failure)) return;
  const status = failure.response?.status;
  const code = failure.response?.data?.error?.code;
  if (status === 409 && code === 'preview_turn_busy') {
    activeRequest.value = null;
    error.value = t('PLUGENT_TEST_CHAT.busy');
  } else if (status === 404) {
    activeRequest.value = null;
    session = null;
    error.value = t('PLUGENT_TEST_CHAT.expired');
  } else if (status >= 400 && status < 500 && status !== 408) {
    activeRequest.value = null;
    error.value = t('PLUGENT_TEST_CHAT.error');
  } else {
    error.value = t('PLUGENT_TEST_CHAT.interrupted');
  }
}

async function checkTurn(body) {
  if (
    !activeRequest.value ||
    pending.value ||
    cancelling.value ||
    !canPreview.value
  )
    return;
  const { shop, id, message } = activeRequest.value;
  activeRequest.value.pollLimit = false;
  const version = generation;
  controller = new AbortController();
  const options = { signal: controller.signal, timeout: requestTimeout };
  const readTurn = async () => {
    const response = await getWorkspace(shop, `${path}/${id}`, options);
    return response.data.data;
  };
  pending.value = true;
  error.value = '';
  try {
    const initial = body
      ? (await createWorkspaceRecord(shop, path, body, options)).data.data
      : await readTurn();
    if (version !== generation) return;
    session = initial.preview_session_id || session;
    const turn = await pollPreviewTurn(initial, {
      isCurrent: () => version === generation,
      readTurn,
    });
    if (!turn || version !== generation) return;
    if (['cancelled', 'superseded'].includes(turn.status)) {
      activeRequest.value = null;
      cancelled.value = true;
      return;
    }
    if (turn.status === 'failed') {
      activeRequest.value = null;
      error.value = t('PLUGENT_TEST_CHAT.failed');
      return;
    }
    if (turn.status !== 'completed') {
      activeRequest.value.pollLimit = true;
      return;
    }
    activeRequest.value = null;
    if (turn.reason_code === 'assistant_disabled' && !savingSettings.value) {
      await loadSettings();
      if (version !== generation) return;
    }
    if (turn.quote_preview) quoteTurn.value = turn.turn_id;
    turns.value.push({
      message,
      ...turn,
    });
    selectedTurnIndex.value = turns.value.length - 1;
    clearDraft();
    await nextTick();
    latest.value?.scrollIntoView?.({ behavior: 'smooth', block: 'end' });
    isScrolledUp.value = false;
  } catch (failure) {
    if (version === generation) handleTurnError(failure);
  } finally {
    if (version === generation) {
      pending.value = false;
      loadUsage();
    }
  }
}

const progressLabel = computed(() => {
  if (cancelling.value) return t('PLUGENT_TEST_CHAT.cancelling');
  if (pending.value) return t('PLUGENT_TEST_CHAT.wait');
  if (activeRequest.value?.pollLimit) return t('PLUGENT_TEST_CHAT.pollLimit');
  return t('PLUGENT_TEST_CHAT.paused');
});

function send() {
  const message = text.value.trim();
  if (
    pending.value ||
    !canPreview.value ||
    !message ||
    activeRequest.value ||
    !isAdmin.value
  )
    return;

  cancelled.value = false;
  quoteTurn.value = null;
  quoteCheck.value = '';
  const id = crypto.randomUUID();
  activeRequest.value = { shop: accountId.value, id, message };
  const body = { request_id: id, preview_session_id: session, text: message };
  checkTurn(body);
}

async function simulateQuote(turn) {
  if (
    turn.turn_id !== quoteTurn.value ||
    quoteCheck.value === 'quoteChecking' ||
    !canPreview.value ||
    !isAdmin.value ||
    activeRequest.value
  )
    return;
  const version = generation;
  const current = () =>
    version === generation && quoteTurn.value === turn.turn_id;
  quoteCheck.value = 'quoteChecking';
  try {
    // Re-read the same Owner-scoped turn. No order endpoint or provider call.
    const response = await getWorkspace(
      accountId.value,
      path + '/' + turn.turn_id,
      {
        timeout: requestTimeout,
      }
    );
    if (!current()) return;
    const fresh = response.data.data;
    const valid =
      fresh.turn_id === turn.turn_id &&
      fresh.status === 'completed' &&
      fresh.outcome === 'answer' &&
      fresh.publication_version === turn.publication_version &&
      fresh.quote_preview?.state === 'ready' &&
      fresh.quote_preview.expires_at === turn.quote_preview.expires_at &&
      fresh.quote_preview.total_bdt === turn.quote_preview.total_bdt &&
      fresh.quote_preview.expires_at * 1000 > Date.now();
    if (valid) quoteCheck.value = 'quoteSimulated';
    else blockQuote(turn);
  } catch (failure) {
    if (!current() || lostAccess(failure)) return;
    if (failure.response?.status === 404) blockQuote(turn);
    else quoteCheck.value = 'quoteRetry';
  }
}
</script>

<template>
  <section
    class="mb-20 min-w-0 flex-1 overflow-y-auto bg-n-background px-4 py-4 md:mb-0 sm:px-8 sm:py-5 lg:flex lg:h-full lg:flex-col lg:overflow-hidden"
  >
    <div
      class="mx-auto flex w-full max-w-6xl flex-col gap-3 lg:min-h-0 lg:flex-1"
    >
      <header class="flex shrink-0 flex-wrap items-center justify-between gap-2">
        <div class="flex min-w-0 flex-wrap items-center gap-2.5">
          <h1 class="text-xl font-semibold tracking-tight text-n-slate-12">
            {{ t('PLUGENT_TEST_CHAT.title') }}
          </h1>
          <span
            v-if="settingsLoaded && previewMode"
            class="inline-flex items-center rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-0.5 text-xs font-medium text-emerald-800 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300"
            data-testid="preview-mode"
            :title="t('PLUGENT_TEST_CHAT.agenticContext')"
          >
            {{ previewMode }} · {{ locale === 'bn' ? 'শুধু-পঠনযোগ্য' : 'Read-only' }}
          </span>
        </div>
        <div v-if="isAdmin" class="flex items-center gap-2">
          <button
            type="button"
            data-testid="toggle-trace-panel"
            class="inline-flex min-h-9 items-center gap-1.5 rounded-lg border border-n-weak bg-n-solid-1 px-3 text-xs font-medium text-n-slate-11 transition-colors duration-150 hover:border-n-brand hover:text-n-brand focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            @click="showTracePanel = !showTracePanel"
          >
            {{
              showTracePanel
                ? locale === 'bn'
                  ? 'লাইভ ট্রেস লুকান'
                  : 'Hide live trace'
                : locale === 'bn'
                  ? 'লাইভ ট্রেস দেখান'
                  : 'Show live trace'
            }}
          </button>
          <Button
            type="button"
            variant="outline"
            color="slate"
            size="sm"
            icon="i-lucide-plus"
            class="min-h-9"
            :label="t('PLUGENT_TEST_CHAT.reset')"
            @click="reset"
          />
        </div>
      </header>
      <p v-if="!isAdmin" role="status">{{ t('PLUGENT_TEST_CHAT.owner') }}</p>
      <template v-else>
        <div
          data-testid="live-session-bar"
          class="flex shrink-0 flex-wrap items-center justify-between gap-2 rounded-xl border border-n-weak bg-n-solid-1 px-3 py-2 text-xs text-n-slate-11 shadow-xs"
          :title="rateLimitTooltip"
        >
          <div class="flex flex-wrap items-center gap-2">
            <router-link
              :to="{ name: 'plugent_answer_preview' }"
              data-testid="snapshot-pill"
              class="inline-flex items-center gap-1.5 rounded-full border border-emerald-200 bg-emerald-50 px-2.5 py-0.5 font-medium text-emerald-800 transition-colors duration-150 hover:border-emerald-400 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300"
            >
              <span class="size-1.5 rounded-full bg-emerald-500" aria-hidden="true" />
              <span v-if="snapshotVersion !== null">
                {{
                  locale === 'bn'
                    ? `লাইভ স্ন্যাপশট #${snapshotVersion}`
                    : `Live Snapshot #${snapshotVersion}`
                }}
              </span>
              <span v-else>
                {{ locale === 'bn' ? 'লাইভ স্ন্যাপশট' : 'Live Snapshot' }}
              </span>
            </router-link>
            <span
              v-if="costTierLabel"
              data-testid="cost-tier-pill"
              class="inline-flex items-center rounded-full border border-n-weak bg-n-alpha-1 px-2.5 py-0.5 font-medium text-n-slate-12"
            >
              {{ costTierLabel }}
            </span>
            <span
              v-else-if="usageUnavailable"
              role="status"
              class="text-n-amber-11"
            >
              {{ t('PLUGENT_TEST_CHAT.usageUnavailable') }}
            </span>
          </div>
          <p
            data-testid="session-metrics"
            class="m-0 font-medium text-n-slate-11"
          >
            {{ sessionMetricsLabel }}
          </p>
        </div>

        <Button
          v-if="resumableHandoff && canPreview"
          type="button"
          variant="outline"
          color="slate"
          class="shrink-0 self-start"
          :label="t('PLUGENT_TEST_CHAT.resume')"
          :disabled="pending || resuming"
          @click="resumeAssistant"
        />

        <div
          class="grid gap-4 lg:min-h-0 lg:flex-1 lg:items-stretch"
          :class="
            showTracePanel
              ? 'lg:grid-cols-[minmax(0,1fr)_21rem]'
              : 'lg:grid-cols-1'
          "
        >
          <div class="relative flex min-h-0 min-w-0 flex-col">
            <div
              ref="chatScrollEl"
              class="min-h-0 flex-1 space-y-4 overflow-y-auto pb-4 pe-1"
              @scroll="handleChatScroll"
            >
              <ol class="m-0 list-none space-y-4 p-0" aria-live="polite">
                <li
                  v-for="(turn, index) in turns"
                  :key="turn.turn_id"
                  :ref="el => setTurnRef(index, el)"
                  data-testid="chat-turn-card"
                  class="cursor-pointer space-y-3 rounded-2xl border bg-n-solid-1 p-4 shadow-sm transition-[border-color,box-shadow] duration-150 sm:p-5"
                  :class="
                    selectedTurnIndex === index
                      ? 'border-n-brand/60 ring-1 ring-n-brand/60'
                      : 'border-n-weak hover:border-n-slate-7'
                  "
                  @click="selectTurn(index)"
                >
                  <p
                    class="ms-auto w-fit max-w-prose whitespace-pre-wrap break-words rounded-2xl rounded-br-sm bg-n-brand px-4 py-2.5 text-sm leading-6 text-white shadow-sm"
                  >
                    {{ turn.message }}
                  </p>
                  <p
                    v-if="turn.reason_code === 'customer_rate_limited'"
                    class="text-sm text-n-slate-11"
                  >
                    {{ t('PLUGENT_TEST_CHAT.rateLimited') }}
                  </p>
                  <div
                    v-else
                    class="w-fit max-w-prose space-y-2 break-words rounded-2xl rounded-bl-sm border border-n-weak bg-n-alpha-1 px-4 py-3 text-sm leading-7 text-n-slate-12"
                  >
                    <template
                      v-for="(block, bIndex) in parseReplyBlocks(
                        turn.reply_text || t('PLUGENT_TEST_CHAT.noReply')
                      )"
                      :key="bIndex"
                    >
                      <p
                        v-if="block.type === 'paragraph'"
                        class="m-0 whitespace-pre-wrap"
                      >
                        <template
                          v-for="(span, sIndex) in block.spans"
                          :key="sIndex"
                        >
                          <strong v-if="span.bold" class="font-semibold">{{
                            span.text
                          }}</strong>
                          <template v-else>{{ span.text }}</template>
                        </template>
                      </p>
                      <ul
                        v-else-if="block.type === 'list'"
                        class="my-1 list-disc space-y-1 ps-5"
                      >
                        <li
                          v-for="(item, iIndex) in block.items"
                          :key="iIndex"
                        >
                          <template
                            v-for="(span, sIndex) in item"
                            :key="sIndex"
                          >
                            <strong v-if="span.bold" class="font-semibold">{{
                              span.text
                            }}</strong>
                            <template v-else>{{ span.text }}</template>
                          </template>
                        </li>
                      </ul>
                      <div v-else class="h-1" aria-hidden="true" />
                    </template>
                  </div>
                  <p
                    v-if="
                      turn.outcome === 'safe_fallback' &&
                      !turnNotice(turn) &&
                      turn.reason_code &&
                      turn.reason_code !== 'customer_rate_limited'
                    "
                    role="status"
                    class="text-xs text-n-amber-11"
                  >
                    {{
                      t('PLUGENT_TEST_CHAT.fallbackNotice', {
                        reason: turn.reason_code,
                      })
                    }}
                  </p>
                  <p
                    v-if="turnNotice(turn)"
                    role="status"
                    class="text-sm text-n-amber-11"
                  >
                    {{
                      t('PLUGENT_TEST_CHAT.' + turnNotice(turn), {
                        seconds: retryDelay(turn),
                      })
                    }}
                  </p>
                  <TestChatQuote
                    v-if="turn.quote_preview && turn.outcome === 'answer'"
                    :quote="turn.quote_preview"
                    :locale="locale"
                    :t="t"
                    :latest="quoteTurn === turn.turn_id && canPreview"
                    :check="quoteCheck"
                    @simulate="simulateQuote(turn)"
                  />
                  <TestChatHandoff
                    :handoff="turn.handoff"
                    :locale="locale"
                  />

                  <div
                    class="flex flex-wrap items-center justify-between gap-2 border-t border-n-weak pt-2.5 text-xs text-n-slate-11"
                  >
                    <p
                      data-testid="turn-meta-strip"
                      class="m-0 min-w-0 truncate"
                    >
                      {{ turnMetaStrip(turn) }}
                    </p>
                    <button
                      type="button"
                      data-testid="turn-details-toggle"
                      class="inline-flex shrink-0 items-center gap-1 rounded px-2 py-1 text-xs font-medium text-n-slate-11 transition-colors duration-150 hover:bg-n-alpha-1 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                      :aria-expanded="isDetailsOpen(turn.turn_id)"
                      @click.stop="toggleDetails(turn.turn_id)"
                    >
                      {{
                        locale === 'bn'
                          ? isDetailsOpen(turn.turn_id)
                            ? 'বিস্তারিত ▴'
                            : 'বিস্তারিত ▾'
                          : isDetailsOpen(turn.turn_id)
                            ? 'Details ▴'
                            : 'Details ▾'
                      }}
                    </button>
                  </div>

                  <div
                    v-if="isDetailsOpen(turn.turn_id)"
                    data-testid="turn-details-drawer"
                    class="space-y-3 rounded-xl border border-n-weak bg-n-alpha-1 p-3 text-xs leading-5 text-n-slate-11"
                    @click.stop
                  >
                    <p
                      v-if="
                        [
                          'unverified_model_text',
                          'rag_model_text',
                          'agentic_model_text',
                        ].includes(turn.reason_code)
                      "
                      role="status"
                      class="m-0 space-y-1 text-n-amber-11"
                    >
                      <span class="block">
                        {{ t('PLUGENT_TEST_CHAT.modelNotice') }}
                      </span>
                      <span
                        v-if="turn.reason_code === 'agentic_model_text'"
                        class="block text-n-slate-11"
                      >
                        {{ t('PLUGENT_TEST_CHAT.agenticModeNote') }}
                      </span>
                      <span
                        v-if="
                          turn.reason_code === 'agentic_model_text' &&
                          hasCalculatorCall(turn)
                        "
                        class="block break-words text-n-amber-11"
                        data-testid="calculator-note"
                      >
                        {{ calculatorNote(turn) }}
                      </span>
                    </p>
                    <p
                      v-if="Number.isInteger(turn.publication_version)"
                      class="m-0 text-n-slate-11"
                    >
                      {{
                        t('PLUGENT_TEST_CHAT.publishedVersion', {
                          version: turn.publication_version,
                        })
                      }}
                    </p>
                    <div class="border-t border-n-weak pt-2">
                      <p class="m-0 font-medium text-n-slate-12">
                        {{ t('PLUGENT_TEST_CHAT.sources') }}
                      </p>
                      <p v-if="!turn.sources?.length" class="m-0 mt-1">
                        {{ t('PLUGENT_TEST_CHAT.noSources') }}
                      </p>
                      <ul v-else class="m-0 mt-1 list-none space-y-1.5 p-0">
                        <li
                          v-for="source in turn.sources"
                          :key="`${source.kind}-${source.id}`"
                          class="break-words"
                        >
                          {{ source.label }}
                          {{ t('PLUGENT_TEST_CHAT.separator') }}
                          {{ t('PLUGENT_TEST_CHAT.revision') }}
                          {{ source.revision }}
                          {{ t('PLUGENT_TEST_CHAT.separator') }}
                          {{ (source.fields_used || []).join(', ') }}
                          <span v-if="source.kind === 'faq'">
                            {{
                              t('PLUGENT_TEST_CHAT.knowledgeReference', {
                                id: source.id,
                              })
                            }}
                          </span>
                          <span v-if="source.reference_id">
                            {{ t('PLUGENT_TEST_CHAT.separator') }}
                            {{ t('PLUGENT_TEST_CHAT.reference') }}
                            {{ source.reference_id }}
                          </span>
                        </li>
                      </ul>
                    </div>
                    <div
                      v-if="turn.trace"
                      class="min-w-0 break-words border-t border-n-weak pt-2 [overflow-wrap:anywhere]"
                      data-testid="execution-trace"
                    >
                      <p class="m-0 font-medium text-n-slate-12">
                        {{ t('PLUGENT_TEST_CHAT.trace') }}
                      </p>
                      <p class="m-0 mt-1">
                        {{
                          t('PLUGENT_TEST_CHAT.traceSummary', {
                            provider: turn.trace.provider || '-',
                            model: turn.trace.model || '-',
                            rounds: turn.trace.rounds ?? 0,
                            tools: turn.trace.tool_calls ?? 0,
                            ms: turn.trace.duration_ms ?? 0,
                          })
                        }}
                      </p>
                      <p
                        v-if="
                          Number.isSafeInteger(turn.trace.unresolved_count) &&
                          turn.trace.unresolved_count > 0
                        "
                        class="m-0"
                      >
                        {{
                          t('PLUGENT_TEST_CHAT.coverageReview', {
                            count: turn.trace.unresolved_count,
                          })
                        }}
                      </p>
                      <p
                        v-if="tokenCount(turn.trace.prompt_bytes) !== null"
                        class="m-0"
                      >
                        {{
                          t('PLUGENT_TEST_CHAT.promptBytes', {
                            count: turn.trace.prompt_bytes,
                          })
                        }}
                      </p>
                      <p
                        v-if="tokenCount(turn.trace.attempts) !== null"
                        class="m-0"
                      >
                        {{
                          t('PLUGENT_TEST_CHAT.traceAttempts', {
                            attempts: turn.trace.attempts,
                          })
                        }}
                      </p>
                      <p
                        v-if="turn.trace.usage"
                        class="m-0 mt-1 break-words"
                        data-testid="trace-tokens"
                      >
                        {{
                          t('PLUGENT_TEST_CHAT.traceTokens', {
                            input: reportedLabel(
                              turn.trace.usage.input_tokens
                            ),
                            output: reportedLabel(
                              turn.trace.usage.output_tokens
                            ),
                            cached: reportedLabel(
                              turn.trace.usage.cached_input_tokens
                            ),
                          })
                        }}
                      </p>
                      <p
                        v-if="
                          tokenCount(turn.trace.usage?.thinking_tokens) !== null
                        "
                        class="m-0"
                      >
                        {{
                          t('PLUGENT_TEST_CHAT.traceThinking', {
                            count: turn.trace.usage.thinking_tokens,
                          })
                        }}
                      </p>
                      <p
                        v-for="note in traceNotes(turn)"
                        :key="note"
                        class="m-0 mt-1"
                        data-testid="trace-note"
                      >
                        {{ t(`PLUGENT_TEST_CHAT.${note}`) }}
                      </p>
                      <ul
                        v-if="roundEvents(turn.trace).length"
                        class="m-0 mt-1.5 list-none space-y-1 p-0"
                        data-testid="trace-rounds"
                      >
                        <li
                          v-for="(event, rIndex) in roundEvents(turn.trace)"
                          :key="`round-${rIndex}`"
                          class="break-words"
                        >
                          {{
                            t('PLUGENT_TEST_CHAT.traceRound', {
                              round: tokenCount(event.round) ?? rIndex + 1,
                              input: tokenCount(event.input_tokens) ?? '-',
                              cached: reportedLabel(event.cached_input_tokens),
                            })
                          }}
                        </li>
                      </ul>
                      <p v-if="!toolEvents(turn.trace).length" class="m-0 mt-1">
                        {{ t('PLUGENT_TEST_CHAT.noToolCalls') }}
                      </p>
                      <ul v-else class="m-0 mt-1.5 list-none space-y-1.5 p-0">
                        <li
                          v-for="(event, eIndex) in toolEvents(turn.trace)"
                          :key="`${event.tool}-${eIndex}`"
                          class="break-words rounded border border-n-weak bg-n-solid-1 px-2.5 py-1.5 font-mono text-[11px]"
                        >
                          {{ formatTraceEvent(event) }}
                          <span
                            v-for="(line, n) in resolvedLines(event)"
                            :key="n"
                            class="mt-0.5 block"
                          >
                            {{
                              t('PLUGENT_TEST_CHAT.resolvedLine', {
                                item: line.item_id,
                                variant: line.variant_id ?? '–',
                                quantity: line.quantity,
                              })
                            }}
                          </span>
                          <span
                            v-if="matchSummary(event)"
                            class="mt-0.5 block"
                            data-testid="trace-matches"
                          >
                            {{ matchSummary(event) }}
                          </span>
                        </li>
                      </ul>
                    </div>
                  </div>
                </li>
              </ol>
              <div ref="latest" />
            </div>

            <button
              v-if="isScrolledUp && turns.length"
              type="button"
              data-testid="floating-ask-next"
              class="absolute bottom-[13.5rem] right-4 z-10 inline-flex items-center rounded-full border border-n-brand/40 bg-n-solid-1 px-3 py-1.5 text-xs font-medium text-n-brand shadow-md transition-colors duration-150 hover:bg-n-brand/10 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="askNext"
            >
              {{ locale === 'bn' ? 'পরবর্তী প্রশ্ন ↓' : 'Ask next ↓' }}
            </button>

            <form
              class="shrink-0 space-y-2.5 rounded-2xl border border-n-weak bg-n-solid-1 p-3 shadow-sm sm:p-4"
              @submit.prevent="send"
            >
              <div class="flex flex-wrap items-center justify-between gap-2">
                <label
                  class="flex items-center gap-2 text-xs font-medium text-n-slate-12"
                >
                  <input
                    :checked="assistantEnabled"
                    :disabled="!settingsLoaded || savingSettings"
                    type="checkbox"
                    class="h-3.5 w-3.5 accent-n-brand"
                    data-testid="assistant-enabled-toggle"
                    @change="toggleAssistant"
                  />
                  {{ t('PLUGENT_TEST_CHAT.enableAssistant') }}
                </label>
                <div
                  v-if="canPreview && !pending && !activeRequest"
                  class="flex flex-wrap gap-1.5"
                  data-testid="quick-prompt-chips"
                >
                  <button
                    v-for="prompt in SHOWCASE_QUICK_PROMPTS"
                    :key="prompt.id"
                    type="button"
                    class="rounded-full border border-n-weak bg-n-alpha-1 px-2.5 py-1 text-[11px] font-medium text-n-slate-11 transition-colors duration-150 hover:border-n-brand hover:bg-n-brand/10 hover:text-n-brand focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                    @click="useQuickPrompt(prompt)"
                  >
                    {{ quickPromptLabel(prompt) }}
                  </button>
                </div>
              </div>
              <p
                v-if="previewReason || settingsError"
                role="status"
                data-testid="preview-policy"
                class="m-0 text-xs text-n-slate-11"
              >
                <span v-if="previewReason">{{ policyNotice }}</span>
                <button
                  type="button"
                  class="ms-2 underline"
                  :disabled="savingSettings"
                  @click="loadSettings"
                >
                  {{ t('PLUGENT_TEST_CHAT.refresh') }}
                </button>
              </p>
              <p
                v-if="settingsError"
                role="alert"
                class="m-0 text-xs text-n-ruby-11"
              >
                {{ settingsError }}
              </p>
              <div class="flex flex-col gap-2 sm:flex-row sm:items-end">
                <div class="min-w-0 flex-1">
                  <label for="plugent-preview-text" class="sr-only">
                    {{ t('PLUGENT_TEST_CHAT.message') }}
                  </label>
                  <textarea
                    id="plugent-preview-text"
                    ref="composerInput"
                    v-model="text"
                    rows="2"
                    maxlength="2000"
                    :placeholder="t('PLUGENT_TEST_CHAT.hint')"
                    :class="workspaceFieldClass"
                    :disabled="!!activeRequest || pending || !canPreview"
                  />
                </div>
                <div v-if="activeRequest" class="flex flex-wrap gap-2">
                  <button
                    v-if="!pending && !cancelling"
                    type="button"
                    data-testid="resume-preview"
                    class="min-h-10 rounded-lg bg-n-brand px-4 text-xs font-medium text-white"
                    :disabled="!canPreview"
                    @click="checkTurn()"
                  >
                    {{ t('PLUGENT_TEST_CHAT.resume') }}
                  </button>
                  <button
                    type="button"
                    data-testid="cancel-preview"
                    class="min-h-10 rounded-lg border border-n-weak px-4 text-xs font-medium"
                    :disabled="cancelling"
                    @click="cancelTurn"
                  >
                    {{ t('PLUGENT_TEST_CHAT.cancel') }}
                  </button>
                </div>
                <Button
                  v-else
                  type="submit"
                  icon="i-lucide-arrow-up"
                  class="min-h-10 w-full shrink-0 sm:w-auto"
                  :label="t('PLUGENT_TEST_CHAT.send')"
                  :disabled="pending || !canPreview || !text.trim()"
                />
              </div>
              <div
                v-if="pending || activeRequest"
                data-testid="typing-indicator"
                class="flex items-center gap-2 text-xs text-n-slate-11"
              >
                <span>{{ progressLabel }}</span>
              </div>
              <p v-if="cancelled" role="status" class="m-0 text-xs">
                {{ t('PLUGENT_TEST_CHAT.cancelledTurn') }}
              </p>
              <p v-if="error" role="alert" class="m-0 text-xs text-n-ruby-11">
                {{ error }}
              </p>
            </form>
          </div>
          <TestChatTracePanel
            v-if="showTracePanel"
            :turn="activeTurn"
            :turn-index="selectedTurnIndex"
            :total-turns="turns.length"
            :locale="locale"
            class="lg:max-h-full lg:overflow-y-auto"
            @select-turn="idx => selectTurn(idx, { scroll: true })"
            @ask-next="askNext"
          />
        </div>
      </template>
    </div>
  </section>
</template>
