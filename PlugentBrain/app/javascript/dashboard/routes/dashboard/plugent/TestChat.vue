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
const latestTurn = computed(() =>
  turns.value.length ? turns.value[turns.value.length - 1] : null
);
const quickPromptLabel = prompt =>
  locale.value === 'bn' ? prompt.labelBn : prompt.labelEn;
function useQuickPrompt(prompt) {
  if (pending.value || activeRequest.value || !canPreview.value) return;
  text.value = prompt.text;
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
    clearDraft();
    await nextTick();
    latest.value?.scrollIntoView?.({ block: 'nearest' });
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
    class="mb-20 min-w-0 flex-1 overflow-y-auto bg-n-background px-4 py-6 md:mb-0 sm:px-10 sm:py-9"
  >
    <div class="mx-auto w-full max-w-6xl space-y-6">
      <header class="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 class="text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ t('PLUGENT_TEST_CHAT.title') }}
          </h1>
          <p
            v-if="settingsLoaded && previewMode"
            class="mt-1 break-words text-sm font-medium text-n-slate-11"
            data-testid="preview-mode"
          >
            {{ t('PLUGENT_TEST_CHAT.modeLabel') }}
            {{ previewMode }}
            <span class="text-n-amber-11">
              {{ t('PLUGENT_TEST_CHAT.verifyHint') }}
            </span>
          </p>
          <p
            v-if="previewMode === 'Agentic'"
            class="mt-1 max-w-prose text-sm text-n-slate-11"
          >
            {{ t('PLUGENT_TEST_CHAT.agenticContext') }}
          </p>
          <p class="mt-1 max-w-prose text-sm leading-6 text-n-slate-11">
            {{ t('PLUGENT_TEST_CHAT.hint') }}
          </p>
        </div>
        <Button
          v-if="isAdmin"
          type="button"
          variant="outline"
          color="slate"
          icon="i-lucide-plus"
          class="min-h-11"
          :label="t('PLUGENT_TEST_CHAT.reset')"
          @click="reset"
        />
      </header>
      <p v-if="!isAdmin" role="status">{{ t('PLUGENT_TEST_CHAT.owner') }}</p>
      <template v-else>
        <Button
          v-if="resumableHandoff && canPreview"
          type="button"
          variant="outline"
          color="slate"
          :label="t('PLUGENT_TEST_CHAT.resume')"
          :disabled="pending || resuming"
          @click="resumeAssistant"
        />
        <aside
          v-if="usage"
          class="grid gap-2 rounded-xl border border-n-weak bg-n-alpha-1 p-4 text-xs leading-5 text-n-slate-11 sm:grid-cols-2"
          aria-live="polite"
        >
          <h2 class="font-semibold text-n-slate-12 sm:col-span-2">
            {{ t('PLUGENT_TEST_CHAT.usage', { date: usage.date }) }}
          </h2>
          <p>
            {{
              t('PLUGENT_TEST_CHAT.modelUsage', {
                used: currency(usage.model_reserved_micro_bdt),
                limit: currency(usage.model_limit_micro_bdt),
              })
            }}
          </p>
          <p>
            {{
              t('PLUGENT_TEST_CHAT.previewPace', {
                limit: usage.preview_turns_per_minute,
              })
            }}
          </p>
        </aside>
        <p v-else-if="usageUnavailable" role="status">
          {{ t('PLUGENT_TEST_CHAT.usageUnavailable') }}
        </p>
        <div class="grid gap-6 lg:grid-cols-[minmax(0,1fr)_20rem] lg:items-start">
          <div class="min-w-0 space-y-6">
        <div class="flex items-center justify-end">
          <button
            type="button"
            data-testid="toggle-trace-panel"
            class="inline-flex min-h-9 items-center gap-1.5 rounded-full border border-n-weak bg-n-solid-1 px-3 text-xs font-medium text-n-slate-11 hover:border-n-brand hover:text-n-brand focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            @click="showTracePanel = !showTracePanel"
          >
            {{
              showTracePanel
                ? locale === 'bn'
                  ? 'ট্রেস প্যানেল লুকান'
                  : 'Hide live trace'
                : locale === 'bn'
                  ? 'ট্রেস প্যানেল দেখান'
                  : 'Show live trace'
            }}
          </button>
        </div>
        <ol class="m-0 list-none space-y-6 p-0" aria-live="polite">
          <li
            v-for="turn in turns"
            :key="turn.turn_id"
            class="space-y-4 rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-sm sm:p-6"
          >
            <p
              class="ms-auto w-fit max-w-prose whitespace-pre-wrap break-words rounded-2xl rounded-br-sm bg-n-brand px-4 py-3 text-sm leading-6 text-white shadow-sm"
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
                <p v-if="block.type === 'paragraph'" class="m-0 whitespace-pre-wrap">
                  <template v-for="(span, sIndex) in block.spans" :key="sIndex">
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
                  <li v-for="(item, iIndex) in block.items" :key="iIndex">
                    <template v-for="(span, sIndex) in item" :key="sIndex">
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
              v-if="
                [
                  'unverified_model_text',
                  'rag_model_text',
                  'agentic_model_text',
                ].includes(turn.reason_code)
              "
              role="status"
              class="text-xs text-n-amber-11"
            >
              {{ t('PLUGENT_TEST_CHAT.modelNotice') }}
              <template v-if="turn.reason_code === 'agentic_model_text'">
                {{ t('PLUGENT_TEST_CHAT.agenticModeNote') }}
                <span class="block break-words" data-testid="calculator-note">
                  {{ calculatorNote(turn) }}
                </span>
              </template>
            </p>
            <p
              v-if="turn.trace"
              class="flex flex-wrap items-center gap-x-2 gap-y-0.5 break-words text-xs text-n-slate-11"
            >
              <span v-if="turn.outcome === 'safe_fallback'">
                {{ t('PLUGENT_TEST_CHAT.fallbackLabel') }}
              </span>
              <span v-else-if="!turn.trace.provider">
                {{ t('PLUGENT_TEST_CHAT.localLabel') }}
              </span>
              <span v-if="turn.trace.provider || turn.trace.model">
                {{
                  [turn.trace.provider, turn.trace.model]
                    .filter(Boolean)
                    .join(' · ')
                }}
              </span>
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
            <p
              v-if="Number.isInteger(turn.publication_version)"
              class="text-xs text-n-slate-11"
            >
              {{
                t('PLUGENT_TEST_CHAT.publishedVersion', {
                  version: turn.publication_version,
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
            <TestChatHandoff :handoff="turn.handoff" :locale="locale" />
            <details
              class="border-t border-n-weak pt-3 text-xs leading-5 text-n-slate-11"
            >
              <summary
                class="cursor-pointer rounded py-2 font-medium text-n-slate-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              >
                {{ t('PLUGENT_TEST_CHAT.sources') }}
              </summary>
              <p v-if="!turn.sources?.length" class="mt-2">
                {{ t('PLUGENT_TEST_CHAT.noSources') }}
              </p>
              <ul v-else class="mt-2 list-none space-y-2 p-0">
                <li
                  v-for="source in turn.sources"
                  :key="`${source.kind}-${source.id}`"
                  class="break-words"
                >
                  {{ source.label }} {{ t('PLUGENT_TEST_CHAT.separator') }}
                  {{ t('PLUGENT_TEST_CHAT.revision') }} {{ source.revision }}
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
            </details>
            <details
              v-if="turn.trace"
              class="min-w-0 break-words border-t border-n-weak pt-3 text-xs leading-5 text-n-slate-11 [overflow-wrap:anywhere]"
              data-testid="execution-trace"
            >
              <summary
                class="cursor-pointer rounded py-2 font-medium text-n-slate-11 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              >
                {{ t('PLUGENT_TEST_CHAT.trace') }}
              </summary>
              <p class="mt-2">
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
              >
                {{
                  t('PLUGENT_TEST_CHAT.coverageReview', {
                    count: turn.trace.unresolved_count,
                  })
                }}
              </p>
              <p v-if="tokenCount(turn.trace.prompt_bytes) !== null">
                {{
                  t('PLUGENT_TEST_CHAT.promptBytes', {
                    count: turn.trace.prompt_bytes,
                  })
                }}
              </p>
              <p v-if="tokenCount(turn.trace.attempts) !== null">
                {{
                  t('PLUGENT_TEST_CHAT.traceAttempts', {
                    attempts: turn.trace.attempts,
                  })
                }}
              </p>
              <p
                v-if="turn.trace.usage"
                class="mt-2 break-words"
                data-testid="trace-tokens"
              >
                {{
                  t('PLUGENT_TEST_CHAT.traceTokens', {
                    input: reportedLabel(turn.trace.usage.input_tokens),
                    output: reportedLabel(turn.trace.usage.output_tokens),
                    cached: reportedLabel(turn.trace.usage.cached_input_tokens),
                  })
                }}
              </p>
              <p v-if="tokenCount(turn.trace.usage?.thinking_tokens) !== null">
                {{
                  t('PLUGENT_TEST_CHAT.traceThinking', {
                    count: turn.trace.usage.thinking_tokens,
                  })
                }}
              </p>
              <p
                v-for="note in traceNotes(turn)"
                :key="note"
                class="mt-1"
                data-testid="trace-note"
              >
                {{ t(`PLUGENT_TEST_CHAT.${note}`) }}
              </p>
              <ul
                v-if="roundEvents(turn.trace).length"
                class="mt-2 list-none space-y-1 p-0"
                data-testid="trace-rounds"
              >
                <li
                  v-for="(event, index) in roundEvents(turn.trace)"
                  :key="`round-${index}`"
                  class="break-words"
                >
                  {{
                    t('PLUGENT_TEST_CHAT.traceRound', {
                      round: tokenCount(event.round) ?? index + 1,
                      input: tokenCount(event.input_tokens) ?? '-',
                      cached: reportedLabel(event.cached_input_tokens),
                    })
                  }}
                </li>
              </ul>
              <p v-if="!toolEvents(turn.trace).length" class="mt-2">
                {{ t('PLUGENT_TEST_CHAT.noToolCalls') }}
              </p>
              <ul v-else class="mt-2 list-none space-y-1.5 p-0">
                <li
                  v-for="(event, index) in toolEvents(turn.trace)"
                  :key="`${event.tool}-${index}`"
                  class="break-words rounded bg-n-alpha-1 px-2.5 py-1.5 font-mono text-[11px]"
                >
                  {{ formatTraceEvent(event) }}
                  <span
                    v-for="(line, n) in resolvedLines(event)"
                    :key="n"
                    class="block"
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
                    class="block"
                    data-testid="trace-matches"
                  >
                    {{ matchSummary(event) }}
                  </span>
                </li>
              </ul>
            </details>
          </li>
        </ol>
        <form
          class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-4 sm:p-6"
          @submit.prevent="send"
        >
          <label
            class="flex min-h-11 items-center gap-3 text-sm font-medium text-n-slate-12"
          >
            <input
              :checked="assistantEnabled"
              :disabled="!settingsLoaded || savingSettings"
              type="checkbox"
              class="h-4 w-4 accent-n-brand"
              data-testid="assistant-enabled-toggle"
              @change="toggleAssistant"
            />
            {{ t('PLUGENT_TEST_CHAT.enableAssistant') }}
          </label>
          <p
            v-if="previewReason || settingsError"
            role="status"
            data-testid="preview-policy"
            class="text-sm text-n-slate-11"
          >
            <span v-if="previewReason">{{ policyNotice }}</span>
            <button
              type="button"
              class="underline"
              :disabled="savingSettings"
              @click="loadSettings"
            >
              {{ t('PLUGENT_TEST_CHAT.refresh') }}
            </button>
          </p>
          <p v-if="settingsError" role="alert" class="text-sm text-n-ruby-11">
            {{ settingsError }}
          </p>
          <div
            v-if="canPreview && !pending && !activeRequest"
            class="flex flex-wrap gap-2"
            data-testid="quick-prompt-chips"
          >
            <button
              v-for="prompt in SHOWCASE_QUICK_PROMPTS"
              :key="prompt.id"
              type="button"
              class="rounded-full border border-n-weak bg-n-alpha-1 px-3 py-1.5 text-xs font-medium text-n-slate-11 transition hover:border-n-brand hover:bg-n-brand/10 hover:text-n-brand focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="useQuickPrompt(prompt)"
            >
              {{ quickPromptLabel(prompt) }}
            </button>
          </div>
          <label
            for="plugent-preview-text"
            class="block text-sm font-medium text-n-slate-12"
          >
            {{ t('PLUGENT_TEST_CHAT.message') }}
          </label>
          <textarea
            id="plugent-preview-text"
            v-model="text"
            rows="2"
            maxlength="2000"
            :class="workspaceFieldClass"
            :disabled="!!activeRequest || pending || !canPreview"
          />
          <div
            v-if="pending || activeRequest"
            data-testid="typing-indicator"
            class="flex items-center gap-2 text-xs text-n-slate-11"
            aria-hidden="true"
          >
            <span class="size-2 animate-bounce rounded-full bg-n-brand [animation-delay:-0.2s]" />
            <span class="size-2 animate-bounce rounded-full bg-n-brand [animation-delay:-0.1s]" />
            <span class="size-2 animate-bounce rounded-full bg-n-brand" />
          </div>
          <p v-if="cancelled" role="status">
            {{ t('PLUGENT_TEST_CHAT.cancelledTurn') }}
          </p>
          <p v-if="error" role="alert" class="text-sm text-n-ruby-11">
            {{ error }}
          </p>
          <div v-if="activeRequest" class="space-y-2">
            <p role="status" class="text-sm text-n-slate-11">
              {{ progressLabel }}
            </p>
            <div class="flex flex-wrap gap-3">
              <button
                v-if="!pending && !cancelling"
                type="button"
                data-testid="resume-preview"
                class="min-h-11 rounded-lg bg-n-brand px-4 text-white"
                :disabled="!canPreview"
                @click="checkTurn()"
              >
                {{ t('PLUGENT_TEST_CHAT.resume') }}
              </button>
              <button
                type="button"
                data-testid="cancel-preview"
                class="min-h-11 rounded-lg border border-n-weak px-4"
                :disabled="cancelling"
                @click="cancelTurn"
              >
                {{ t('PLUGENT_TEST_CHAT.cancel') }}
              </button>
            </div>
          </div>
          <Button
            v-else
            type="submit"
            icon="i-lucide-arrow-up"
            class="min-h-11 w-full sm:w-auto"
            :label="t('PLUGENT_TEST_CHAT.send')"
            :disabled="pending || !canPreview || !text.trim()"
          />
        </form>
        <div ref="latest" />
          </div>
          <TestChatTracePanel
            v-if="showTracePanel"
            :turn="latestTurn"
            :locale="locale"
            class="lg:sticky lg:top-6"
          />
        </div>
      </template>
    </div>
  </section>
</template>
