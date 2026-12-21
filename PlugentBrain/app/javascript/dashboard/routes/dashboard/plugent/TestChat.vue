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
import TestChatHandoff from './TestChatHandoff.vue';
import PhotoMatchCard from './PhotoMatchCard.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { workspaceFieldClass, workspaceFileClass } from './workspaceStyles';
import { pollPreviewTurn } from './previewPolling';

const { accountId } = useAccount();
const { isAdmin } = useAdmin();
const { t, locale } = usePlugentLocale();
const path = 'test_chat/turns';
const text = ref('');
const turns = ref([]);
const pending = ref(false);
const resumedHandoff = ref(null);
const resuming = ref(false);
const resumableHandoff = computed(() => {
  const handoff = turns.value.findLast(
    turn => !turn.recorded && turn.outcome === 'would_handoff'
  );
  return handoff?.turn_id === resumedHandoff.value ? null : handoff;
});
const error = ref('');
const settingsError = ref('');
const settingsLoaded = ref(false);
const savingSettings = ref(false);
const settingsRevision = ref(0);
const activeRequest = ref(null);
const cancelling = ref(false);
const requestTimeout = 15000;
const latest = ref(null);
const photo = ref(null);
const photoInput = ref(null);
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
const photoEnabled = computed(() => usage.value?.photo_enabled === true);
watch(photoEnabled, enabled => {
  if (!enabled) photo.value = null;
});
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
  error.value = '';
  activeRequest.value = null;
  cancelling.value = false;
  photo.value = null;
  if (photoInput.value) photoInput.value.value = '';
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

async function loadHistory() {
  if (!isAdmin.value || !accountId.value) return;
  const shop = accountId.value;
  const version = generation;
  try {
    const response = await getWorkspace(shop, path);
    if (version !== generation || shop !== accountId.value || !isAdmin.value)
      return;
    const history = Array.isArray(response.data.data) ? response.data.data : [];
    const currentIds = new Set(turns.value.map(turn => turn.turn_id));
    turns.value = [
      ...history
        .filter(turn => !currentIds.has(turn.turn_id))
        .map(turn => ({ ...turn, recorded: true })),
      ...turns.value,
    ];
  } catch (failure) {
    if (version === generation) lostAccess(failure);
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
    loadHistory();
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

function roundEvents(trace) {
  if (!Array.isArray(trace.events)) return [];
  return trace.events
    .slice(0, 32)
    .filter(event => event?.type === 'model_round');
}

function tokenCount(value) {
  return Number.isSafeInteger(value) && value >= 0 ? value : null;
}

// Providers that do not report cached tokens show "not reported", never zero.
function cachedLabel(value) {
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
  return `${tool} (${status}) · ${ms}ms`;
}

function clearDraft() {
  text.value = '';
  photo.value = null;
  if (photoInput.value) photoInput.value.value = '';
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
    if (turn.status === 'failed') {
      activeRequest.value = null;
      error.value = t('PLUGENT_TEST_CHAT.failed');
      return;
    }
    if (turn.status !== 'completed') return;
    activeRequest.value = null;
    if (turn.reason_code === 'assistant_disabled' && !savingSettings.value) {
      await loadSettings();
      if (version !== generation) return;
    }
    turns.value.push({
      message: message || t('PLUGENT_TEST_CHAT.photo'),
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
  return t('PLUGENT_TEST_CHAT.paused');
});

function send() {
  const message = text.value.trim();
  if (
    pending.value ||
    !canPreview.value ||
    (!message && !photo.value) ||
    activeRequest.value ||
    !isAdmin.value
  )
    return;

  const id = crypto.randomUUID();
  activeRequest.value = { shop: accountId.value, id, message };
  let body = { request_id: id, preview_session_id: session, text: message };
  if (photo.value) {
    body = new FormData();
    body.append('request_id', id);
    if (session) body.append('preview_session_id', session);
    body.append('text', message);
    body.append('photo', photo.value);
  }
  checkTurn(body);
}
</script>

<template>
  <section
    class="h-full min-w-0 flex-1 overflow-y-auto bg-n-background px-4 py-6 pb-24 sm:px-10 sm:py-9"
  >
    <div class="mx-auto w-full max-w-4xl space-y-6">
      <header class="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 class="text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ t('PLUGENT_TEST_CHAT.title') }}
          </h1>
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
          <p v-if="photoEnabled">
            {{
              t('PLUGENT_TEST_CHAT.photoUsage', {
                used: usage.photo_attempts,
                limit: usage.photo_limit,
              })
            }}
          </p>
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
        <ol class="m-0 list-none space-y-6 p-0" aria-live="polite">
          <li
            v-for="turn in turns"
            :key="turn.turn_id"
            class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-4 sm:p-6"
          >
            <p v-if="turn.recorded" class="text-xs text-n-slate-11">
              {{ t('PLUGENT_TEST_CHAT.recorded') }}
            </p>
            <p
              class="ms-auto w-fit max-w-prose whitespace-pre-wrap break-words rounded-xl bg-n-alpha-2 px-4 py-3 text-sm leading-6 text-n-slate-12"
            >
              {{ turn.message }}
            </p>
            <p
              v-if="turn.reason_code === 'customer_rate_limited'"
              class="text-sm text-n-slate-11"
            >
              {{ t('PLUGENT_TEST_CHAT.rateLimited') }}
            </p>
            <p
              v-else
              class="max-w-prose whitespace-pre-wrap break-words text-sm leading-7 text-n-slate-12"
            >
              {{ turn.reply_text || t('PLUGENT_TEST_CHAT.noReply') }}
            </p>
            <p
              v-if="
                turn.outcome === 'safe_fallback' &&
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
            <p v-if="turn.trace" class="break-words text-xs text-n-slate-11">
              <span v-if="turn.reason_code === 'offline_verified_answer'">
                {{ locale === 'bn' ? 'অফলাইন উত্তর' : 'Offline fallback' }}
              </span>
              <span v-else-if="turn.outcome === 'safe_fallback'">
                {{ locale === 'bn' ? 'বিকল্প উত্তর' : 'Safe fallback' }}
              </span>
              <span v-else-if="!turn.trace.provider">
                {{ locale === 'bn' ? 'স্থানীয় উত্তর' : 'Local reply' }}
              </span>
              <span v-if="turn.trace.provider || turn.trace.model">
                {{
                  [turn.trace.provider, turn.trace.model]
                    .filter(Boolean)
                    .join(' · ')
                }}
              </span>
            </p>
            <TestChatHandoff :handoff="turn.handoff" :locale="locale" />
            <ul
              v-if="turn.cards?.length"
              class="m-0 grid list-none gap-3 p-0 sm:grid-cols-3"
            >
              <PhotoMatchCard
                v-for="card in turn.cards"
                :key="card.id"
                :account-id="accountId"
                :card="card"
                @choose="
                  !activeRequest &&
                    (text = t('PLUGENT_TEST_CHAT.askPrice', {
                      product: $event,
                    }))
                "
              />
            </ul>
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
              class="border-t border-n-weak pt-3 text-xs leading-5 text-n-slate-11"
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
                v-if="turn.trace.usage"
                class="mt-2 break-words"
                data-testid="trace-tokens"
              >
                {{
                  t('PLUGENT_TEST_CHAT.traceTokens', {
                    input: tokenCount(turn.trace.usage.input_tokens) ?? 0,
                    output: tokenCount(turn.trace.usage.output_tokens) ?? 0,
                    cached: cachedLabel(turn.trace.usage.cached_input_tokens),
                  })
                }}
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
                      cached: cachedLabel(event.cached_input_tokens),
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
          <label
            v-if="canPreview && photoEnabled"
            class="grid gap-2 text-sm font-medium text-n-slate-11"
          >
            {{ t('PLUGENT_TEST_CHAT.photo') }}
            <input
              ref="photoInput"
              type="file"
              accept="image/jpeg,image/png,image/webp"
              :class="workspaceFileClass"
              :disabled="!!activeRequest || pending"
              @change="photo = $event.target.files?.[0] ?? null"
            />
          </label>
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
            :disabled="pending || !canPreview || (!text.trim() && !photo)"
          />
        </form>
        <div ref="latest" />
      </template>
    </div>
  </section>
</template>
