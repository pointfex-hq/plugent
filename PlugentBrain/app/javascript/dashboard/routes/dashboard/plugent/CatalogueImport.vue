<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import ShopFields from './ShopFields.vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass, workspaceFileClass } from './workspaceStyles';
import { useRouter } from 'vue-router';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';

const { t, locale } = usePlugentLocale();
const { accountId, route, accountScopedRoute } = useAccount();
const router = useRouter();
const file = ref(null);
const preview = ref(null);
const mappingOptions = ref(null);
const columns = ref({});
const result = ref(null);
const visibleRows = ref([]);
const fieldPanel = ref(null);
const fieldEditor = ref(null);
watch(preview, () => { visibleRows.value = []; });
function addAttribute(header) {
  fieldEditor.value.startAttribute(header);
  fieldPanel.value.open = true;
  fieldPanel.value.scrollIntoView({ block: 'nearest' });
}
function assignCreated(row) {
  if (!mappingOptions.value?.fields.includes(row.storage_key)) return;
  const index = mappingOptions.value.headers.indexOf(row.definition.label);
  if (index >= 0 && !columns.value[index]) columns.value[index] = row.storage_key;
}
function selectAll(checked) {
  visibleRows.value = checked ? preview.value.accepted.map(item => item.row) : [];
}
const error = ref('');
const busy = ref(false);
let generation = 0;
const importPath = 'catalogue/import';
const mappingReady = computed(() => {
  const meta = mappingOptions.value;
  if (!meta) return false;
  const choices = Object.values(columns.value);
  return (
    meta.headers.every((_, index) => columns.value[index]) &&
    new Set(choices).size === choices.length &&
    meta.required_fields.every(field =>
      choices.includes(field) || (field === 'price_mode' && choices.includes('price_bdt'))
    )
  );
});
const fieldLabel = field => {
  const definitions =
    mappingOptions.value?.definitions || preview.value?.definitions || {};
  const definition = definitions[field];
  if (!definition) return t('PLUGENT_IMPORT.fields.' + field);
  return [
    definition.label,
    definition.unit,
    t('PLUGENT_SETUP.' + definition.publication),
  ]
    .filter(Boolean)
    .join(' · ');
};
function refreshFields(rows) {
  if (!mappingOptions.value) return;
  const meta = mappingOptions.value;
  const active = rows.filter(
    row => row.publication !== 'retired' && row.definition.kind !== 'topic'
  );
  const builtins = meta.fields.filter(key => !meta.definitions?.[key]);
  meta.definitions = Object.fromEntries(
    active.map(row => [
      row.storage_key,
      { ...row.definition, publication: row.publication },
    ])
  );
  meta.fields = [...new Set([...builtins, ...Object.keys(meta.definitions)])];
  columns.value = Object.fromEntries(
    Object.entries(columns.value).filter(
      ([index, choice]) =>
        choice === 'skip_' + index || meta.fields.includes(choice)
    )
  );
}
function reviewedValues({ custom_fields: customFields, ...item }) {
  return { ...item, ...customFields };
}

function reviewedValue(field, value) {
  if (field === 'source_rows') return value.join(', ');
  if (Array.isArray(value))
    return value
      .map(
        row =>
          Object.entries(row.options)
            .map(([key, option]) => fieldLabel(key) + ' ' + option)
            .join(' / ') +
          ' · ' +
          (row.price_bdt ?? t('PLUGENT_DETAILS.inherit')) +
          ' · ' +
          (row.stock ?? t('PLUGENT_DETAILS.unknown'))
      )
      .join('; ');
  if (value == null) return t('PLUGENT_IMPORT.emptyValue');
  if (field === 'kind' || field === 'price_mode')
    return t(`PLUGENT_CATALOGUE.${value}`);
  return value;
}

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
  mappingOptions.value = null;
  columns.value = {};
  preview.value = null;
  result.value = null;
  error.value = '';
  router.replace({ query: { ...route.query, preview: undefined } });
}

function uploadBody() {
  const body = new FormData();
  body.append('file', file.value);
  return body;
}

const inspectHeaders = () =>
  run(async (shop, current) => {
    if (!file.value) return;
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/headers`,
      uploadBody()
    );
    if (!current()) return;
    const meta = data.data;
    mappingOptions.value = meta;
    columns.value = {};
    const suggestions = Object.entries(meta.suggestions || {});
    for (const [header, field] of suggestions) {
      if (suggestions.filter(([, key]) => key === field).length !== 1) continue;
      columns.value[meta.headers.indexOf(header)] = field;
    }
    preview.value = null;
    result.value = null;
    await router.replace({ query: { ...route.query, preview: undefined } });
  });

const upload = (mapping = null) =>
  run(async (shop, current) => {
    if (!file.value) return;
    const body = uploadBody();
    if (mapping) body.append('mapping', JSON.stringify(mapping));
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/preview`,
      body
    );
    if (!current()) return;
    mappingOptions.value = null;
    preview.value = data.data;
    result.value = null;
    await router.replace({
      query: { ...route.query, preview: data.data.preview_id },
    });
  });

function previewMapped() {
  if (!mappingReady.value) return;
  const mapping = Object.fromEntries(
    mappingOptions.value.headers.map((header, index) => [
      columns.value[index],
      header,
    ])
  );
  upload(mapping);
}

const confirm = () =>
  run(async (shop, current) => {
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/confirm`,
      {
        preview_id: preview.value.preview_id,
        confirmed: true,
        ...(visibleRows.value.length ? { visible_rows: visibleRows.value } : {}),
      }
    );
    if (!current()) return;
    result.value = data.data;
    preview.value = null;
  });

function restore() {
  generation += 1;
  file.value = null;
  mappingOptions.value = null;
  columns.value = {};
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
        <a href="/plugent-demo.csv" download class="block text-sm text-n-brand underline">
          {{ locale === 'bn' ? 'নমুনা পণ্যের CSV ডাউনলোড করুন' : 'Download sample catalogue CSV' }}
        </a>
        <form class="flex flex-wrap items-end gap-4" @submit.prevent="upload()">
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
          <Button
            class="min-h-11"
            type="button"
            variant="ghost"
            :disabled="busy || !file"
            :label="t('PLUGENT_IMPORT.map')"
            @click="inspectHeaders"
          />
        </form>
        <form
          v-if="mappingOptions"
          class="space-y-3"
          aria-labelledby="catalogue-import-mapping"
          @submit.prevent="previewMapped"
        >
          <h2 id="catalogue-import-mapping" class="font-semibold">
            {{ t('PLUGENT_IMPORT.mappingTitle') }}
          </h2>
          <p class="text-sm text-n-slate-11">
            {{ t('PLUGENT_IMPORT.mappingHelp') }}
          </p>
          <div class="grid gap-3 md:grid-cols-2">
            <div
              v-for="(header, index) in mappingOptions.headers"
              :key="index"
              class="grid gap-1 text-sm"
            >
              <strong>{{ header }}</strong>
              <span class="break-words">{{
                mappingOptions.samples?.[index]
              }}</span>
              <span v-if="mappingOptions.suggestions?.[header]"
                >{{ t('PLUGENT_IMPORT.suggested') }}
                {{ fieldLabel(mappingOptions.suggestions[header]) }}</span
              >
              <select
                v-model="columns[index]"
                :class="workspaceFieldClass"
                :aria-label="header"
                required
                :disabled="busy"
              >
                <option :value="undefined" disabled>
                  {{ t('PLUGENT_IMPORT.emptyMapping') }}
                </option>
                <option :value="'skip_' + index">
                  {{ t('PLUGENT_IMPORT.skip') }}
                </option>
                <option
                  v-for="field in mappingOptions.fields"
                  :key="field"
                  :value="field"
                  :disabled="
                    columns[index] !== field &&
                    Object.values(columns).includes(field)
                  "
                >
                  {{ fieldLabel(field) }}
                </option>
              </select>
              <button
                v-if="!columns[index]"
                class="text-start text-n-brand underline"
                type="button"
                :disabled="busy"
                @click="addAttribute(header)"
              >{{ t('PLUGENT_IMPORT.addField') }}</button>
            </div>
          </div>
          <Button
            class="min-h-11"
            type="submit"
            :disabled="busy || !mappingReady"
            :label="t('PLUGENT_IMPORT.previewMapped')"
          />
        </form>
        <details v-if="mappingOptions" ref="fieldPanel">
          <summary class="cursor-pointer text-n-brand">
            {{ t('PLUGENT_SETUP.shopFields') }}
          </summary>
          <ShopFields
            ref="fieldEditor"
            @created="assignCreated"
            :key="accountId"
            :account-id="accountId"
            @updated="refreshFields"
          />
        </details>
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
        <label v-if="preview.accepted.length" class="flex items-center gap-2 font-medium">
          <input type="checkbox" :disabled="busy"
            :checked="visibleRows.length === preview.accepted.length"
            :indeterminate="visibleRows.length > 0 && visibleRows.length < preview.accepted.length"
            @change="selectAll($event.target.checked)" />
          {{ t('PLUGENT_IMPORT.allVisible', { count: visibleRows.length }) }}
        </label>
        <ul
          v-if="preview.accepted.length"
          class="max-h-40 list-disc overflow-auto ps-5 text-sm"
        >
          <li v-for="item in preview.accepted" :key="item.row">
            <label class="inline-flex items-center gap-2 text-sm">
              <input v-model="visibleRows" type="checkbox" :value="item.row" :disabled="busy" />
              {{ t('PLUGENT_IMPORT.visible') }} · {{ item.name }}
            </label>
            <span v-if="item.values" class="font-semibold">
              {{ t('PLUGENT_IMPORT.acceptedRow', { row: item.row }) }}
            </span>
            <dl
              v-if="item.values"
              class="mb-2 grid grid-cols-2 gap-x-3 text-sm"
            >
              <template
                v-for="(value, field) in reviewedValues(item.values)"
                :key="field"
              >
                <dt>{{ fieldLabel(field) }}</dt>
                <dd class="break-words">{{ reviewedValue(field, value) }}</dd>
              </template>
            </dl>
            <template v-else>
              {{ item.name }} <span v-if="item.sku">· {{ item.sku }}</span>
            </template>
          </li>
        </ul>
        <ul
          v-if="preview.notes.length"
          class="max-h-56 space-y-1 overflow-auto text-sm"
        >
          <li v-for="(note, index) in preview.notes" :key="index">
            {{ t('PLUGENT_IMPORT.row', { row: note.row, field: note.field }) }}
            {{ t(`PLUGENT_IMPORT.notes.${note.code}`) }}
            <RouterLink
              v-if="note.item_id"
              class="text-n-brand underline"
              :to="
                accountScopedRoute('plugent_catalogue_details', {
                  itemId: note.item_id,
                })
              "
              >{{ t('PLUGENT_IMPORT.reviewItem') }}</RouterLink
            >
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
        <RouterLink class="block font-semibold text-n-brand underline"
          :to="accountScopedRoute('plugent_answer_preview')">
          {{ t('PLUGENT_IMPORT.review') }}
        </RouterLink>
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
