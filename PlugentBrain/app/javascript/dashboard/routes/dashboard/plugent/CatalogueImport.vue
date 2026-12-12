<script setup>
import { onBeforeUnmount, ref, watch } from 'vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFileClass } from './workspaceStyles';
import { useRouter } from 'vue-router';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';

const { t } = usePlugentLocale();
const { accountId, route, accountScopedRoute } = useAccount();
const router = useRouter();
const file = ref(null);
const preview = ref(null);
const result = ref(null);
const error = ref('');
const busy = ref(false);
let generation = 0;
const importPath = 'catalogue/import';

async function run(action) {
  if (busy.value) return;
  const shop = accountId.value;
  const request = generation;
  const current = () => generation === request;
  error.value = '';
  busy.value = true;
  try {
    await action(shop, current);
  } catch (failure) {
    if (current())
      error.value =
        failure.response?.data?.error?.message || t('PLUGENT_IMPORT.failed');
  } finally {
    if (current()) busy.value = false;
  }
}

const downloadTemplate = () =>
  run(async (shop, current) => {
    const reply = await getWorkspace(shop, `${importPath}/template`, {
      responseType: 'arraybuffer',
    }).catch(failure => {
      if (failure.response?.data instanceof ArrayBuffer) {
        try {
          failure.response.data = JSON.parse(
            new TextDecoder().decode(failure.response.data)
          );
        } catch {
          // Leave network or proxy errors to the generic message.
        }
      }
      throw failure;
    });
    if (!current()) return;
    const name =
      reply.headers['content-disposition']?.match(/filename="([^"]+)"/)?.[1];
    const url = URL.createObjectURL(
      new Blob([reply.data], { type: 'text/csv;charset=utf-8' })
    );
    const link = document.createElement('a');
    link.href = url;
    link.download = name || 'plugent-import.csv';
    link.click();
    setTimeout(() => URL.revokeObjectURL(url), 1_000);
  });

function chooseFile(event) {
  file.value = event.target.files?.[0] || null;
  preview.value = null;
  result.value = null;
  error.value = '';
  router.replace({ query: { ...route.query, preview: undefined } });
}

const upload = () =>
  run(async (shop, current) => {
    if (!file.value) return;
    const body = new FormData();
    body.append('file', file.value);
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/preview`,
      body
    );
    if (!current()) return;
    preview.value = data.data;
    result.value = null;
    await router.replace({
      query: { ...route.query, preview: data.data.preview_id },
    });
  });

const confirm = () =>
  run(async (shop, current) => {
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/confirm`,
      {
        preview_id: preview.value.preview_id,
        confirmed: true,
      }
    );
    if (!current()) return;
    result.value = data.data;
    preview.value = null;
  });

function restore() {
  generation += 1;
  file.value = null;
  preview.value = null;
  result.value = null;
  error.value = '';
  busy.value = false;
  const id = route.query.preview;
  if (typeof id !== 'string' || !/^[a-f0-9-]{36}$/i.test(id)) return;

  run(async (shop, current) => {
    const { data } = await getWorkspace(shop, `${importPath}/preview/${id}`);
    if (!current()) return;
    result.value = data.data.result || null;
    preview.value = result.value ? null : data.data;
  });
}

watch(accountId, restore, { immediate: true, flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
});
</script>

<template>
  <main
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 pb-24 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-4xl space-y-7">
      <header class="space-y-2">
        <h1 class="text-2xl font-semibold tracking-tight">
          {{ t('PLUGENT_IMPORT.title') }}
        </h1>
        <p class="text-sm text-n-slate-11">{{ t('PLUGENT_IMPORT.help') }}</p>
        <RouterLink
          class="text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          :to="accountScopedRoute('plugent_setup')"
        >
          {{ t('PLUGENT_SETUP.title') }}
        </RouterLink>
      </header>
      <div
        class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <Button
          class="min-h-11"
          type="button"
          variant="ghost"
          :disabled="busy"
          :label="t('PLUGENT_IMPORT.download')"
          @click="downloadTemplate"
        />
        <form class="flex flex-wrap items-end gap-4" @submit.prevent="upload">
          <label class="grid gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_IMPORT.file') }}
            <input
              :key="accountId"
              type="file"
              :class="workspaceFileClass"
              accept=".csv,text/csv"
              :disabled="busy"
              required
              @change="chooseFile"
            />
          </label>
          <Button
            class="min-h-11"
            type="submit"
            :disabled="busy || !file"
            :label="t('PLUGENT_IMPORT.preview')"
          />
        </form>
        <p v-if="busy" role="status">{{ t('PLUGENT_IMPORT.working') }}</p>
        <p v-if="error" role="alert" class="text-sm text-n-ruby-11">
          {{ error }}
        </p>
      </div>

      <section
        v-if="preview"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ t('PLUGENT_IMPORT.ready', { count: preview.valid_count }) }}
        </h2>
        <p class="text-sm text-n-slate-11">
          {{ t('PLUGENT_IMPORT.previewHelp') }}
        </p>
        <ul
          v-if="preview.accepted.length"
          class="max-h-40 list-disc overflow-auto ps-5 text-sm"
        >
          <li v-for="item in preview.accepted" :key="item.row">
            {{ item.name }} <span v-if="item.sku">· {{ item.sku }}</span>
          </li>
        </ul>
        <ul
          v-if="preview.notes.length"
          class="max-h-56 space-y-1 overflow-auto text-sm"
        >
          <li v-for="(note, index) in preview.notes" :key="index">
            {{ t('PLUGENT_IMPORT.row', { row: note.row, field: note.field }) }}
            {{ t(`PLUGENT_IMPORT.notes.${note.code}`) }}
          </li>
        </ul>
        <Button
          class="min-h-11"
          type="button"
          :label="t('PLUGENT_IMPORT.confirm', { count: preview.valid_count })"
          :disabled="busy || !preview.valid_count"
          @click="confirm"
        />
      </section>

      <section
        v-if="result"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <p role="status">
          {{ t('PLUGENT_IMPORT.imported', { count: result.created_count }) }}
        </p>
        <RouterLink
          class="text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
          :to="accountScopedRoute('plugent_catalogue')"
        >
          {{ t('PLUGENT_SETUP.openCatalogue') }}
        </RouterLink>
      </section>
    </div>
  </main>
</template>
