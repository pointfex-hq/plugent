<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import ShopFields from './ShopFields.vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass, workspaceSelectClass } from './workspaceStyles';
import { useRouter } from 'vue-router';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';

const { t, tm, locale } = usePlugentLocale();
const { accountId, route, accountScopedRoute } = useAccount();
const router = useRouter();
const file = ref(null);
const isDragging = ref(false);
const fileSizeLabel = computed(() => {
  const bytes = file.value?.size;
  if (!Number.isFinite(bytes)) return '';
  if (bytes < 1024) return `${bytes} B`;
  return `${(bytes / 1024).toFixed(1)} KB`;
});
function onDragOver(event) {
  event.preventDefault();
  if (!busy.value) isDragging.value = true;
}
function onDragLeave() {
  isDragging.value = false;
}
function onDrop(event) {
  event.preventDefault();
  isDragging.value = false;
  if (busy.value) return;
  const dropped = event.dataTransfer?.files?.[0];
  if (dropped) {
    chooseFile({ target: { files: [dropped] } });
  }
}
function clearSelectedFile() {
  file.value = null;
  mappingOptions.value = null;
  columns.value = {};
}
const preview = ref(null);
const mappingOptions = ref(null);
const columns = ref({});
const result = ref(null);
const visibleRows = ref([]);
const fieldPanel = ref(null);
const fieldEditor = ref(null);
const text = (en, bn) => (locale?.value === 'bn' ? bn : en);
const updateExisting = ref(false);
const chosen = ref([]);
const newLabels = ref({});
const unknown = header =>
  mappingOptions.value?.new_columns?.some(f => f.label === header);
const pendingFields = computed(() =>
  (mappingOptions.value?.headers || []).flatMap((header, i) => {
    const choice = columns.value[i];
    if (!choice?.startsWith('new:')) return [];
    const [, type] = choice.split(':');
    return [
      {
        i,
        label: (newLabels.value[i] ?? header).trim(),
        public: type !== 'private',
        kind: type === 'option' ? 'axis' : 'attribute',
      },
    ];
  })
);
const accepted = computed(() => preview.value?.accepted || []);
const additions = computed(() =>
  accepted.value
    .filter(i => !i.values?.update && chosen.value.includes(i.row))
    .map(i => i.row)
);
const updates = computed(() =>
  accepted.value
    .filter(i => i.values?.update && chosen.value.includes(i.row))
    .map(i => i.row)
);
const savedIssues = ref([]);
const issues = computed(() =>
  (preview.value?.notes || savedIssues.value).filter(
    note => note.code !== 'image_missing'
  )
);
watch(preview, () => {
  visibleRows.value = [];
  chosen.value = accepted.value.filter(i => !i.values?.update).map(i => i.row);
});
watch(chosen, () => {
  visibleRows.value = visibleRows.value.filter(id => chosen.value.includes(id));
});
function addAttribute(header) {
  fieldEditor.value.startAttribute(header);
  fieldPanel.value.open = true;
  fieldPanel.value.scrollIntoView({ block: 'nearest' });
}
function assignCreated(row) {
  if (!mappingOptions.value?.fields.includes(row.storage_key)) return;
  const index = mappingOptions.value.headers.indexOf(row.definition.label);
  if (index >= 0 && !columns.value[index])
    columns.value[index] = row.storage_key;
}
function selectAll(checked) {
  visibleRows.value = checked ? [...additions.value] : [];
}

const requestError = ref('');
const errorMessage = computed(
  () =>
    requestError.value &&
    (tm('PLUGENT_CATALOGUE.errors')[requestError.value] ||
      t('PLUGENT_CATALOGUE.errors.unavailable'))
);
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
    pendingFields.value.every(f => f.label && f.label.length <= 160) &&
    ((updateExisting.value && choices.includes('sku')) ||
      meta.required_fields.every(
        field =>
          choices.includes(field) ||
          (field === 'price_mode' && choices.includes('price_bdt'))
      ))
  );
});
const fieldLabel = field => {
  const definitions =
    mappingOptions.value?.definitions || preview.value?.definitions || {};
  const definition = definitions[field];
  if (!definition) return tm('PLUGENT_IMPORT.fields')[field] || field;
  return [
    definition.label,
    definition.unit,
    tm('PLUGENT_SETUP')[definition.publication],
  ]
    .filter(Boolean)
    .join(' · ');
};
function downloadIssues() {
  const lines = issues.value.map(n => [
    n.row,
    fieldLabel(n.field),
    tm('PLUGENT_IMPORT.notes')[n.code] || t('PLUGENT_IMPORT.failed'),
  ]);
  const csv = [
    [text('Row', 'সারি'), text('Column', 'কলাম'), text('Reason', 'কারণ')],
    ...lines,
  ]
    .map(line =>
      line
        .map(
          v =>
            '"' +
            String(v)
              .replace(/^[=+@-]/, "'$&")
              .replaceAll('"', '""') +
            '"'
        )
        .join(',')
    )
    .join('\r\n');
  const link = document.createElement('a');
  link.href = URL.createObjectURL(
    new Blob(['\uFEFF', csv], { type: 'text/csv;charset=utf-8' })
  );
  link.download = 'catalogue-review.csv';
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}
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
        choice === 'skip_' + index ||
        choice.startsWith('new:') ||
        meta.fields.includes(choice)
    )
  );
}
function reviewedValues({ custom_fields: customFields, update, ...item }) {
  const fields = { ...item, ...customFields };
  if (!update) return fields;
  const old = { ...update.before, ...update.before.custom_fields };
  return Object.fromEntries(
    Object.entries(fields).filter(([key, value]) => {
      if (key === 'variants') return value.length > 0;
      if (update.changed_fields?.includes(key)) return true;
      if (!Object.hasOwn(old, key)) return false;
      if (key === 'price_bdt' && value != null && old[key] != null)
        return Number(value) !== Number(old[key]);
      return String(value ?? '') !== String(old[key] ?? '');
    })
  );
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
          (row.before
            ? (row.before.price_bdt ?? t('PLUGENT_DETAILS.inherit')) + ' → '
            : '') +
          (row.price_bdt ?? t('PLUGENT_DETAILS.inherit')) +
          ' · ' +
          (row.before
            ? (row.before.stock ?? t('PLUGENT_DETAILS.unknown')) + ' → '
            : '') +
          (row.stock ?? t('PLUGENT_DETAILS.unknown'))
      )
      .join('; ');
  if (value == null) return t('PLUGENT_IMPORT.emptyValue');
  if (field === 'kind' || field === 'price_mode')
    return tm('PLUGENT_CATALOGUE')[value] || value;
  return value;
}

function previousValue(values, field) {
  const old = values.update.before;
  return reviewedValue(field, old.custom_fields?.[field] ?? old[field]);
}
async function run(action) {
  if (busy.value) return;
  const shop = accountId.value;
  const request = generation;
  const current = () => generation === request;

  requestError.value = '';
  busy.value = true;
  try {
    await action(shop, current);
  } catch (failure) {
    if (current())
      requestError.value = failure.response?.data?.error?.code || 'unavailable';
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
  savedIssues.value = [];
  updateExisting.value = false;
  newLabels.value = {};
  file.value = event.target.files?.[0] || null;
  mappingOptions.value = null;
  columns.value = {};
  preview.value = null;
  result.value = null;

  requestError.value = '';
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
    meta.headers.forEach((header, i) => {
      if (unknown(header)) columns.value[i] = 'new:private:' + i;
      if (header === 'image_reference') columns.value[i] = 'skip_' + i;
    });
    const suggestions = Object.entries(meta.suggestions || {});
    suggestions.forEach(([header, field]) => {
      if (suggestions.filter(([, key]) => key === field).length !== 1) return;
      columns.value[meta.headers.indexOf(header)] = field;
    });
    preview.value = null;
    result.value = null;
    await router.replace({ query: { ...route.query, preview: undefined } });
  });

const upload = () =>
  run(async (shop, current) => {
    if (!file.value) return;
    const meta = mappingOptions.value;
    const pending = pendingFields.value;
    if (pending.length) {
      const created = await createWorkspaceRecord(shop, 'shop_fields', {
        columns: pending.map(({ label, kind, public: approved }) => ({
          label,
          kind,
          public: approved,
        })),
      });
      if (!current()) return;
      created.data.data.forEach((row, index) => {
        columns.value[pending[index].i] = row.storage_key;
        meta.fields.push(row.storage_key);
        meta.definitions ||= {};
        meta.definitions[row.storage_key] = {
          ...row.definition,
          publication: row.publication,
        };
      });
      meta.new_columns = [];
    }
    const mapping = Object.fromEntries(
      meta.headers.map((header, i) => [columns.value[i], header])
    );
    const body = uploadBody();
    body.append('mapping', JSON.stringify(mapping));
    if (updateExisting.value && Object.values(columns.value).includes('sku'))
      body.append('update_existing', 'true');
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
  upload();
}

const confirm = () =>
  run(async (shop, current) => {
    const { data } = await createWorkspaceRecord(
      shop,
      `${importPath}/confirm`,
      {
        preview_id: preview.value.preview_id,
        confirmed: true,
        ...(accepted.value.some(i => i.values?.update) ||
        chosen.value.length !== accepted.value.length
          ? { create_rows: additions.value, update_rows: updates.value }
          : {}),
        ...(visibleRows.value.length
          ? { visible_rows: visibleRows.value }
          : {}),
      }
    );
    if (!current()) return;
    savedIssues.value = issues.value;
    result.value = data.data;
    preview.value = null;
  });

function restore() {
  savedIssues.value = [];
  updateExisting.value = false;
  newLabels.value = {};
  generation += 1;
  file.value = null;
  mappingOptions.value = null;
  columns.value = {};
  preview.value = null;
  result.value = null;

  requestError.value = '';
  busy.value = false;
  const id = route.query.preview;
  if (typeof id !== 'string' || !/^[a-f0-9-]{36}$/i.test(id)) return;

  run(async (shop, current) => {
    const { data } = await getWorkspace(shop, `${importPath}/preview/${id}`);
    if (!current()) return;
    result.value = data.data.result || null;
    savedIssues.value = data.data.notes || [];
    preview.value = result.value ? null : data.data;
  });
}

watch(accountId, restore, { immediate: true, flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
});
const changeArrow = '→';
const separator = '·';
const countLabel = count => '(' + count + ')';
</script>

<template>
  <main
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 mb-20 md:mb-0 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-4xl space-y-7">
      <header class="space-y-2">
        <h1 class="text-2xl font-semibold tracking-tight">
          {{ t('PLUGENT_IMPORT.title') }}
        </h1>
        <div class="flex flex-wrap items-center justify-between gap-2">
          <RouterLink
            class="text-n-brand"
            :to="accountScopedRoute('plugent_catalogue')"
          >
            {{ t('PLUGENT_CATALOGUE.title') }}
          </RouterLink>
          <button
            class="min-h-11 font-medium text-n-brand"
            type="button"
            @click="locale = locale === 'bn' ? 'en' : 'bn'"
          >
            {{ text('বাংলা', 'English') }}
          </button>
        </div>
        <ol class="grid list-none grid-cols-3 gap-3 text-sm">
          <li
            v-for="(step, i) in [
              text('Upload', 'আপলোড'),
              text('Check columns', 'কলাম যাচাই'),
              text('Review & save', 'যাচাই ও সংরক্ষণ'),
            ]"
            :key="step"
            class="border-t-2 py-2"
            :class="
              i === (result || preview ? 2 : mappingOptions ? 1 : 0)
                ? 'text-n-brand border-n-brand font-semibold'
                : 'text-n-slate-11 border-n-weak'
            "
          >
            {{ i + 1 }} {{ separator }} {{ step }}
          </li>
        </ol>
        <p v-if="!preview && !result" class="text-sm text-n-slate-11">
          {{ t('PLUGENT_IMPORT.help') }}
        </p>
      </header>
      <div
        class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <template v-if="!preview && !result">
          <Button
            class="min-h-11"
            type="button"
            variant="ghost"
            :disabled="busy"
            :label="t('PLUGENT_IMPORT.download')"
            @click="downloadTemplate"
          />
          <a
            href="/plugent-demo.csv"
            download
            class="block text-sm text-n-brand underline"
          >
            {{
              text(
                'Download sample catalogue CSV',
                'নমুনা পণ্যের CSV ডাউনলোড করুন'
              )
            }}
          </a>
          <form
            class="flex flex-wrap items-end gap-4"
            @submit.prevent="inspectHeaders"
          >
            <label class="grid w-full min-w-0 gap-2 text-sm">
              {{ t('PLUGENT_IMPORT.file') }}
              <input
                :key="accountId"
                type="file"
                class="peer sr-only"
                accept=".csv,text/csv"
                :disabled="busy"
                required
                @change="chooseFile"
              />
              <span
                data-testid="csv-dropzone"
                class="flex min-h-24 cursor-pointer flex-col items-center justify-center gap-2 rounded-xl border-2 border-dashed p-5 text-center transition-colors peer-focus-visible:ring-2 peer-focus-visible:ring-n-brand"
                :class="
                  isDragging
                    ? 'border-n-brand bg-n-brand/5'
                    : 'border-n-weak bg-n-alpha-1 hover:border-n-slate-7'
                "
                @dragover="onDragOver"
                @dragleave="onDragLeave"
                @drop="onDrop"
              >
                <span class="font-medium text-n-brand">{{
                  file
                    ? text('Replace CSV file', 'অন্য CSV ফাইল বাছুন')
                    : text(
                        'Drag & drop your CSV here, or click to browse',
                        'এখানে CSV ফাইল টেনে আনুন বা ক্লিক করে বাছুন'
                      )
                }}</span>
                <span
                  class="flex flex-wrap items-center justify-center gap-2 text-xs text-n-slate-11"
                >
                  <span v-if="file" class="rounded-full border border-n-brand/30 bg-n-brand/10 px-2.5 py-0.5 font-medium text-n-brand">
                    {{ file.name }}
                    <template v-if="fileSizeLabel"> · {{ fileSizeLabel }}</template>
                  </span>
                  <span v-else>{{
                    text('UTF-8 CSV · up to 500 rows · 1 MB max', 'UTF-8 CSV · সর্বোচ্চ ৫০০ সারি · ১ MB')
                  }}</span>
                </span>
              </span>
            </label>
            <button
              v-if="file && !busy"
              type="button"
              class="min-h-11 rounded-lg border border-n-weak px-3 text-sm text-n-slate-11 hover:text-n-slate-12"
              @click="clearSelectedFile"
            >
              {{ text('Remove file', 'ফাইল সরান') }}
            </button>
            <Button
              class="min-h-11"
              type="button"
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
              {{
                text(
                  'Match a name and price or pricing type. New details stay private unless you choose to share them.',
                  'নাম ও দাম বা মূল্যের ধরন মেলান। শেয়ার না করলে নতুন তথ্য ব্যক্তিগত থাকবে।'
                )
              }}
            </p>
            <p
              v-if="
                mappingOptions.samples?.some(v =>
                  /@|(?:[0-9০-৯][\s()-]*){8}/.test(v || '')
                )
              "
              class="text-sm"
              role="status"
            >
              {{
                text(
                  'Some samples look like contact information. Check before sharing.',
                  'নমুনায় যোগাযোগের তথ্য থাকতে পারে। শেয়ার করার আগে যাচাই করুন।'
                )
              }}
            </p>
            <label
              v-if="Object.values(columns).includes('sku')"
              class="block text-sm"
            >
              <input
                v-model="updateExisting"
                type="checkbox"
                :disabled="busy"
              />
              {{
                text(
                  'Review updates to existing SKUs. Blank cells keep the current value.',
                  'একই SKU-এর পরিবর্তন যাচাই করুন। ফাঁকা ঘরে আগের তথ্য থাকবে।'
                )
              }}
            </label>
            <p
              v-if="mappingOptions.samples?.some(v => v?.includes('�'))"
              role="alert"
            >
              {{
                text(
                  'Check the text. Save your file as CSV UTF-8 if it looks wrong.',
                  'লেখা ঠিক না থাকলে CSV UTF-8 হিসেবে সেভ করুন।'
                )
              }}
            </p>
            <div class="grid gap-3 md:grid-cols-2">
              <div
                v-for="(header, index) in mappingOptions.headers"
                :key="index"
                class="grid min-w-0 content-start gap-1 break-words text-sm"
              >
                <strong>{{ header }}</strong>
                <span class="break-words">{{
                  mappingOptions.samples?.[index]
                }}</span>
                <span v-if="mappingOptions.suggestions?.[header]">
                  {{ t('PLUGENT_IMPORT.suggested') }}
                  {{ fieldLabel(mappingOptions.suggestions[header]) }}
                </span>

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
                  <option
                    v-if="unknown(header)"
                    :value="'new:private:' + index"
                  >
                    {{ text('Private detail', 'ব্যক্তিগত তথ্য') }}
                  </option>
                  <option v-if="unknown(header)" :value="'new:detail:' + index">
                    {{ text('Public detail', 'প্রকাশযোগ্য তথ্য') }}
                  </option>
                  <option v-if="unknown(header)" :value="'new:option:' + index">
                    {{ text('Public option', 'প্রকাশযোগ্য বিকল্প') }}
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
                <input
                  v-if="columns[index]?.startsWith('new:')"
                  :value="newLabels[index] ?? header"
                  :aria-label="text('Label for ', 'নাম ') + header"
                  :class="workspaceFieldClass"
                  required
                  maxlength="160"
                  :disabled="busy"
                  @input="newLabels[index] = $event.target.value"
                />
                <button
                  v-if="!columns[index]"
                  class="text-start text-n-brand underline"
                  type="button"
                  :disabled="busy"
                  @click="addAttribute(header)"
                >
                  {{ t('PLUGENT_IMPORT.addField') }}
                </button>
              </div>
            </div>
            <p v-if="pendingFields.length" class="text-sm">
              {{
                text(
                  'Continuing saves these new field definitions. Products are saved only after review.',
                  'এগোলে নতুন কলামের সংজ্ঞা সংরক্ষিত হবে। পণ্য যাচাইয়ের পর সংরক্ষণ হবে।'
                )
              }}
              {{ separator }} {{ pendingFields.filter(f => !f.public).length }}
              {{ text('private', 'ব্যক্তিগত') }}
            </p>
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
              :key="accountId"
              :account-id="accountId"
              @created="assignCreated"
              @updated="refreshFields"
            />
          </details>
        </template>
        <button
          v-else
          type="button"
          class="text-n-brand"
          :disabled="busy"
          @click="chooseFile({ target: { files: [] } })"
        >
          {{ text('Choose another file', 'অন্য ফাইল বাছুন') }}
        </button>
        <p v-if="busy" role="status">{{ t('PLUGENT_IMPORT.working') }}</p>
        <p v-if="errorMessage" role="alert" class="text-sm text-n-ruby-11">
          {{ errorMessage }}
        </p>
      </div>

      <section
        v-if="preview"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ t('PLUGENT_IMPORT.ready', { count: preview.valid_count }) }}
        </h2>
        <p class="text-sm">
          {{
            text(
              'New items start hidden. Existing items keep their visibility. Review changes separately before publishing to the AI.',
              'নতুন পণ্য লুকানো থাকবে। পুরোনো পণ্যের দৃশ্যমানতা বদলাবে না। AI-তে প্রকাশের আগে আলাদা করে যাচাই করুন।'
            )
          }}
        </p>
        <label v-if="additions.length" class="flex items-center gap-2">
          <input
            type="checkbox"
            :disabled="busy"
            :checked="visibleRows.length === additions.length"
            :indeterminate="
              visibleRows.length > 0 && visibleRows.length < additions.length
            "
            @change="selectAll($event.target.checked)"
          />
          {{
            text(
              'Make selected new items visible in draft',
              'বাছাই করা নতুন পণ্য খসড়ায় দৃশ্যমান করুন'
            )
          }}
          {{ countLabel(visibleRows.length) }}
        </label>
        <label v-if="accepted.some(i => i.values?.update)" class="block">
          <input
            type="checkbox"
            :disabled="busy"
            :checked="chosen.length === accepted.length"
            @change="
              chosen = $event.target.checked ? accepted.map(i => i.row) : []
            "
          />
          {{ text('Select all rows', 'সব সারি বাছুন') }}
        </label>
        <ul class="max-h-96 divide-y divide-n-weak overflow-auto text-sm">
          <li v-for="item in accepted" :key="item.row" class="space-y-2 py-3">
            <div class="flex flex-wrap justify-between gap-3">
              <label class="min-w-0 break-words font-semibold">
                <input
                  v-model="chosen"
                  type="checkbox"
                  :value="item.row"
                  :disabled="busy"
                />
                {{
                  item.values?.update
                    ? text('Update', 'পরিবর্তন')
                    : text('Add', 'যোগ')
                }}
                {{ separator }} {{ item.name }} {{ item.sku }}
              </label>
              <label v-if="!item.values?.update && chosen.includes(item.row)">
                <input
                  v-model="visibleRows"
                  type="checkbox"
                  :value="item.row"
                  :disabled="busy"
                />
                {{ t('PLUGENT_IMPORT.visible') }}
              </label>
            </div>
            <details v-if="item.values" :open="!!item.values.update">
              <summary class="cursor-pointer text-n-brand">
                {{ t('PLUGENT_IMPORT.acceptedRow', { row: item.row }) }}
                {{ separator }}
                {{ text('Details', 'বিবরণ') }}
              </summary>
              <dl class="grid grid-cols-2 gap-2 break-words py-2">
                <template
                  v-for="(value, field) in reviewedValues(item.values)"
                  :key="field"
                >
                  <dt>{{ fieldLabel(field) }}</dt>
                  <dd>
                    <span v-if="item.values.update && field !== 'variants'">
                      {{ previousValue(item.values, field) }}
                      {{ changeArrow }}
                    </span>
                    {{ reviewedValue(field, value) }}
                  </dd>
                </template>
              </dl>
            </details>
          </li>
        </ul>
        <p>
          {{ text('New', 'নতুন') }} {{ additions.length }} {{ separator }}
          {{ text('Updates', 'পরিবর্তন') }} {{ updates.length }}
        </p>
        <button
          v-if="issues.length"
          class="text-n-brand"
          type="button"
          @click="downloadIssues"
        >
          {{ text('Download review notes', 'যাচাইয়ের তালিকা ডাউনলোড') }}
          {{ countLabel(issues.length) }}
        </button>
        <ul
          v-if="issues.length"
          class="max-h-56 space-y-1 overflow-auto text-sm"
        >
          <li v-for="(note, index) in issues" :key="index">
            {{
              t('PLUGENT_IMPORT.row', {
                row: note.row,
                field: fieldLabel(note.field),
              })
            }}
            {{
              tm('PLUGENT_IMPORT.notes')[note.code] ||
              t('PLUGENT_IMPORT.failed')
            }}
            <RouterLink
              v-if="note.item_id"
              class="text-n-brand underline"
              :to="
                accountScopedRoute('plugent_catalogue_details', {
                  itemId: note.item_id,
                })
              "
            >
              {{ t('PLUGENT_IMPORT.reviewItem') }}
            </RouterLink>
          </li>
        </ul>
        <Button
          class="min-h-11"
          type="button"
          :label="t('PLUGENT_IMPORT.confirm', { count: chosen.length })"
          :disabled="busy || !chosen.length"
          @click="confirm"
        />
      </section>

      <section
        v-if="result"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <p v-if="result.created_count || !result.updated_count" role="status">
          {{ t('PLUGENT_IMPORT.imported', { count: result.created_count }) }}
        </p>
        <p>
          {{
            text(
              'Review changes before publishing. Test Chat uses the last published version.',
              'প্রকাশের আগে পরিবর্তন যাচাই করুন। টেস্ট চ্যাট সর্বশেষ প্রকাশিত তথ্য ব্যবহার করে।'
            )
          }}
        </p>
        <button
          v-if="issues.length"
          type="button"
          class="text-n-brand"
          @click="downloadIssues"
        >
          {{ text('Download review notes', 'যাচাইয়ের তালিকা ডাউনলোড') }}
          {{ countLabel(issues.length) }}
        </button>
        <p v-if="result.updated_count">
          {{ text('Updated', 'পরিবর্তিত') }} {{ separator }}
          {{ result.updated_count }}
        </p>
        <RouterLink
          class="block text-n-brand"
          :to="accountScopedRoute('plugent_test_chat')"
        >
          {{ text('Try in Test Chat', 'টেস্ট চ্যাটে দেখুন') }}
        </RouterLink>
        <RouterLink
          class="block font-semibold text-n-brand underline"
          :to="accountScopedRoute('plugent_answer_preview')"
        >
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
