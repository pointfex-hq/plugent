<script setup>
import { nextTick, onBeforeUnmount, ref, watch } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePlugentLocale } from './usePlugentLocale';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';
import TestChatHandoff from './TestChatHandoff.vue';

const { accountId } = useAccount();
const { isAdmin } = useAdmin();
const { t, locale } = usePlugentLocale();
const path = 'test_chat/turns';
const text = ref('');
const turns = ref([]);
const pending = ref(false);
const error = ref('');
const retry = ref(null);
const latest = ref(null);
let session = null;
let generation = 0;
let controller;

function reset() {
  generation += 1;
  controller?.abort();
  session = null;
  pending.value = false;
  text.value = '';
  turns.value = [];
  error.value = '';
  retry.value = null;
}

watch(accountId, reset);
onBeforeUnmount(reset);

async function send() {
  const message = text.value.trim();
  if (!message || pending.value || !isAdmin.value) return;
  const shop = accountId.value;
  const version = generation;
  controller = new AbortController();
  const { signal } = controller;
  const requestId =
    retry.value?.text === message ? retry.value.id : crypto.randomUUID();
  retry.value = { text: message, id: requestId };
  pending.value = true;
  error.value = '';
  try {
    const result = await createWorkspaceRecord(
      shop,
      path,
      { request_id: requestId, preview_session_id: session, text: message },
      { signal }
    );
    if (version !== generation) return;
    let turn = result.data.data;
    session = turn.preview_session_id;
    for (let check = 0; check < 48; check += 1) {
      if (turn.status === 'completed' || turn.status === 'failed') break;
      await new Promise(resolve => setTimeout(resolve, 500));
      if (version !== generation) return;
      const response = await getWorkspace(shop, `${path}/${turn.turn_id}`, {
        signal,
      });
      if (version !== generation) return;
      turn = response.data.data;
    }
    if (turn.status !== 'completed') throw new Error('preview');
    turns.value.push({ message, ...turn });
    text.value = '';
    retry.value = null;
    await nextTick();
    latest.value?.scrollIntoView?.({ block: 'nearest' });
  } catch (_error) {
    if (version === generation) error.value = t('PLUGENT_TEST_CHAT.error');
  } finally {
    if (version === generation) pending.value = false;
  }
}
</script>

<template>
  <section class="h-full overflow-y-auto bg-n-background px-3 py-5 sm:px-8">
    <div class="mx-auto w-full max-w-3xl space-y-4">
      <header class="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 class="text-xl font-semibold text-n-slate-12">
            {{ t('PLUGENT_TEST_CHAT.title') }}
          </h1>
          <p class="text-sm text-n-slate-11">{{ t('PLUGENT_TEST_CHAT.hint') }}</p>
        </div>
        <button
          v-if="isAdmin"
          type="button"
          class="rounded-md border border-n-weak px-3 py-2 text-sm text-n-slate-12"
          @click="reset"
        >
          {{ t('PLUGENT_TEST_CHAT.reset') }}
        </button>
      </header>
      <p v-if="!isAdmin" role="status">{{ t('PLUGENT_TEST_CHAT.owner') }}</p>
      <template v-else>
        <ol class="space-y-3" aria-live="polite">
          <li
            v-for="turn in turns"
            :key="turn.turn_id"
            class="space-y-2 rounded-lg border border-n-weak bg-n-solid-1 p-3"
          >
            <p class="break-words text-sm text-n-slate-11">{{ turn.message }}</p>
            <p class="whitespace-pre-wrap break-words text-n-slate-12">
              {{ turn.reply_text || t('PLUGENT_TEST_CHAT.noReply') }}
            </p>
            <TestChatHandoff :handoff="turn.handoff" :locale="locale" />
            <details class="text-sm text-n-slate-11">
              <summary class="cursor-pointer font-medium text-n-slate-12">
                {{ t('PLUGENT_TEST_CHAT.sources') }}
              </summary>
              <p v-if="!turn.sources?.length" class="mt-2">
                {{ t('PLUGENT_TEST_CHAT.noSources') }}
              </p>
              <ul v-else class="mt-2 space-y-1">
                <li v-for="source in turn.sources" :key="source.id" class="break-words">
                  {{ source.label }} · {{ t('PLUGENT_TEST_CHAT.revision') }}
                  {{ source.revision }} · {{ source.fields_used.join(', ') }}
                </li>
              </ul>
            </details>
          </li>
        </ol>
        <form class="space-y-2" @submit.prevent="send">
          <label for="plugent-preview-text" class="block text-sm font-medium text-n-slate-12">
            {{ t('PLUGENT_TEST_CHAT.message') }}
          </label>
          <textarea
            id="plugent-preview-text"
            v-model="text"
            rows="2"
            maxlength="2000"
            class="w-full rounded-lg border border-n-weak bg-n-solid-1 p-3 text-n-slate-12"
            :disabled="pending"
          />
          <p v-if="error" role="alert" class="text-sm text-n-ruby-11">{{ error }}</p>
          <button
            type="submit"
            class="rounded-md bg-n-blue-9 px-4 py-2 text-sm font-medium text-white disabled:opacity-50"
            :disabled="pending || !text.trim()"
          >
            {{ t(pending ? 'PLUGENT_TEST_CHAT.wait' : 'PLUGENT_TEST_CHAT.send') }}
          </button>
        </form>
        <div ref="latest" />
      </template>
    </div>
  </section>
</template>
