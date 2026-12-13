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
const error = ref('');
const settingsError = ref('');
const settingsLoaded = ref(false);
const savingSettings = ref(false);
const settingsRevision = ref(0);
const retry = ref(null);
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
const usageUnavailable = ref(false);
let session = null;
let generation = 0;
let settingsScope = 0;
let controller;
let activeRequest = null;

function reset() {
  if (activeRequest) {
    const { shop, id } = activeRequest;
    deleteWorkspaceRecord(shop, `${path}/${id}`).catch(() => {});
    activeRequest = null;
  }
  generation += 1;
  controller?.abort();
  session = null;
  pending.value = false;
  text.value = '';
  turns.value = [];
  error.value = '';
  retry.value = null;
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
  if (!trace?.events) return [];
  return trace.events.filter(event => event.type === 'tool_call');
}

function formatTraceEvent(event) {
  const status = event.error ? `${event.status}: ${event.error}` : event.status;
  const args =
    event.arguments && typeof event.arguments === 'object'
      ? ` · ${JSON.stringify(event.arguments)}`
      : '';
  const summary = event.result_summary ? ` -> ${event.result_summary}` : '';
  return `${event.tool} (${status}) · ${event.duration_ms ?? 0}ms${args}${summary}`;
}

async function send() {
  const message = text.value.trim();
  const attachment = photo.value;
  if (
    !canPreview.value ||
    (!message && !attachment) ||
    pending.value ||
    !isAdmin.value
  )
    return;
  const shop = accountId.value;
  const version = generation;
  controller = new AbortController();
  const { signal } = controller;
  const requestId =
    retry.value?.text === message && retry.value.photo === attachment
      ? retry.value.id
      : crypto.randomUUID();
  retry.value = { text: message, photo: attachment, id: requestId };
  let body = {
    request_id: requestId,
    preview_session_id: session,
    text: message,
  };
  if (attachment) {
    const form = new FormData();
    form.append('request_id', requestId);
    if (session) form.append('preview_session_id', session);
    form.append('text', message);
    form.append('photo', attachment);
    body = form;
  }
  activeRequest = { shop, id: requestId };
  pending.value = true;
  error.value = '';
  try {
    const result = await createWorkspaceRecord(shop, path, body, { signal });
    if (version !== generation) return;
    let turn = result.data.data;
    session = turn.preview_session_id;
    turn = await pollPreviewTurn(turn, {
      isCurrent: () => version === generation,
      readTurn: async id => {
        const response = await getWorkspace(shop, `${path}/${id}`, { signal });
        return response.data.data;
      },
    });
    if (!turn || version !== generation) return;
    if (turn.status !== 'completed') throw new Error('preview');
    if (turn.reason_code === 'assistant_disabled' && !savingSettings.value) {
      await loadSettings();
      if (version !== generation) return;
    }
    turns.value.push({
      message: message || t('PLUGENT_TEST_CHAT.photo'),
      ...turn,
    });
    text.value = '';
    retry.value = null;
    photo.value = null;
    if (photoInput.value) photoInput.value.value = '';
    await nextTick();
    latest.value?.scrollIntoView?.({ block: 'nearest' });
  } catch (failure) {
    if (version !== generation) return;
    if (lostAccess(failure)) return;
    error.value = t('PLUGENT_TEST_CHAT.error');
  } finally {
    if (version === generation) {
      pending.value = false;
      activeRequest = null;
      loadUsage();
    }
  }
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
                  text = t('PLUGENT_TEST_CHAT.askPrice', { product: $event })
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
            v-if="canPreview"
            class="grid gap-2 text-sm font-medium text-n-slate-11"
          >
            {{ t('PLUGENT_TEST_CHAT.photo') }}
            <input
              ref="photoInput"
              type="file"
              accept="image/jpeg,image/png,image/webp"
              :class="workspaceFileClass"
              :disabled="pending"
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
            :disabled="pending || !canPreview"
          />
          <p v-if="error" role="alert" class="text-sm text-n-ruby-11">
            {{ error }}
          </p>
          <Button
            type="submit"
            icon="i-lucide-arrow-up"
            class="min-h-11 w-full sm:w-auto"
            :is-loading="pending"
            :label="
              pending
                ? t('PLUGENT_TEST_CHAT.wait')
                : t('PLUGENT_TEST_CHAT.send')
            "
            :disabled="pending || !canPreview || (!text.trim() && !photo)"
          />
        </form>
        <div ref="latest" />
      </template>
    </div>
  </section>
</template>
