<script setup>
import { normalizeDigits } from './catalogueNumbers';
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import ShopFields from './ShopFields.vue';
import { useRouter } from 'vue-router';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import {
  createWorkspaceRecord,
  deleteWorkspaceRecord,
  getWorkspace,
  updateWorkspace,
} from './workspaceApi';

const { t, tm, locale } = usePlugentLocale();
const text = (en, bn) => (locale.value === 'bn' ? bn : en);
const detailSearch = ref('');
const stockLabel = state =>
  ({
    in_stock: text('In stock', 'মজুত আছে'),
    out_of_stock: text('Out of stock', 'মজুত নেই'),
  })[state] || t('PLUGENT_DETAILS.unknown');
const { accountId, accountScopedRoute, route } = useAccount();
const { isAdmin } = useAdmin();
const router = useRouter();
const itemId = computed(() => route.params.itemId);
const path = computed(() => `catalogue/${itemId.value}`);
const item = ref(null);
const draft = ref(null);
const custom = ref([]);
const definitions = ref([]);
const itemZero = ref(false);
const optionZero = ref(false);
const approved = ref(false);
const variantApproved = ref(false);
const zeroPrice = value => value !== '' && value != null && Number(value) === 0;
const definitionFor = key =>
  definitions.value.find(field => field.storage_key === key);
const labelFor = key => definitionFor(key)?.definition.label || key;
function eligible(kind) {
  return definitions.value.filter(field => {
    const d = field.definition;
    if (field.publication === 'retired' || d.kind !== kind) return false;
    if (d.scope === 'category') return d.category === draft.value.category;
    if (d.scope === 'item') return d.item_id === item.value.id;
    return d.scope === 'shop';
  });
}
function fieldRevisions(fields) {
  return Object.fromEntries(
    Object.keys(fields)
      .filter(definitionFor)
      .map(key => [key, definitionFor(key).revision])
  );
}
function changes() {
  const current = Object.fromEntries(
    custom.value.map(row => [row.key, row.value])
  );
  const previous = item.value.custom_fields;
  const keys = new Set([...Object.keys(current), ...Object.keys(previous)]);
  return Object.fromEntries(
    [...keys]
      .filter(key => current[key] !== previous[key])
      .map(key => [key, current[key] ?? null])
  );
}
const diff = computed(() => {
  if (!item.value || !draft.value) return [];
  const previous = item.value;
  const standard = Object.entries(draft.value).filter(
    ([key, value]) => String(previous[key] ?? '') !== String(value ?? '')
  );
  return [...standard, ...Object.entries(changes())].map(([key, value]) => ({
    label: labelFor(key),
    before: previous.custom_fields[key] ?? previous[key] ?? '—',
    after: value ?? '—',
  }));
});
watch(
  [draft, custom],
  () => {
    approved.value = false;
  },
  { deep: true }
);
const error = ref('');
const requestError = ref('');
const errorMessage = computed(
  () =>
    error.value ||
    (requestError.value &&
      (tm('PLUGENT_CATALOGUE.errors')[requestError.value] ||
        t('PLUGENT_CATALOGUE.errors.unavailable')))
);
const message = ref('');
const loading = ref(true);
const busy = ref(false);
const willArchive = ref(false);
const newOption = () => ({ key: '', value: '' });
const newVariant = () => ({ options: [newOption()], price_bdt: '', stock: '' });
const variant = ref(newVariant());
watch(
  variant,
  () => {
    variantApproved.value = false;
  },
  { deep: true }
);
let generation = 0;

const inputClass = workspaceFieldClass;

function reportError(failure) {
  requestError.value = failure.response?.data?.error?.code || 'unavailable';
}

function pairs(data) {
  return Object.entries(data).map(([key, value]) => ({
    key,
    value,
  }));
}

function toFields(rows) {
  const keys = rows.map(row => row.key);
  if (new Set(keys).size !== keys.length) {
    error.value = t('PLUGENT_DETAILS.uniqueKeys');
    return null;
  }
  return Object.fromEntries(rows.map(row => [row.key, row.value]));
}

async function load(shop, itemPath, request) {
  loading.value = true;
  try {
    const { data } = await getWorkspace(shop, itemPath, {
      params: { workspace: true },
    });
    if (request !== generation) return;
    item.value = data.data;
    itemZero.value = false;
    optionZero.value = false;
    variantApproved.value = false;
    const {
      revision,
      name,
      sku,
      kind,
      price_mode,
      price_bdt,
      stock,
      status,
      description,
      category,
      custom_fields,
    } = data.data;
    draft.value = {
      revision,
      name,
      sku: sku || '',
      kind,
      price_mode,
      price_bdt: price_bdt || '',
      stock: stock ?? '',
      status,
      description,
      category: category || '',
    };
    custom.value = pairs(custom_fields);
  } catch (failure) {
    if (request === generation) reportError(failure);
  } finally {
    if (request === generation) loading.value = false;
  }
}

function reset() {
  generation += 1;
  detailSearch.value = '';
  definitions.value = [];
  item.value = null;
  draft.value = null;
  custom.value = [];
  variant.value = newVariant();
  willArchive.value = false;
  loading.value = true;
  busy.value = false;
  message.value = '';
  error.value = '';
  requestError.value = '';
  if (!isAdmin.value || !accountId.value || !itemId.value) {
    loading.value = false;
    return;
  }
  load(accountId.value, path.value, generation);
}

async function run(action, reload = true) {
  if (busy.value) return;
  const shop = accountId.value;
  const itemPath = path.value;
  const request = generation;
  busy.value = true;
  error.value = '';
  requestError.value = '';
  message.value = '';
  try {
    await action(shop, itemPath);
    if (request !== generation) return;
    variant.value = newVariant();
    message.value = t('PLUGENT_DETAILS.saved');
    if (reload) await load(shop, itemPath, request);
    else await router.push(accountScopedRoute('plugent_catalogue'));
  } catch (failure) {
    if (request === generation) reportError(failure);
  } finally {
    if (request === generation) busy.value = false;
  }
}

function saveItem() {
  if (!toFields(custom.value)) return;
  const fields = changes();
  if (draft.value.status === 'visible' && !approved.value) return;
  if (
    draft.value.price_mode === 'fixed' &&
    zeroPrice(draft.value.price_bdt) &&
    !itemZero.value
  )
    return;
  const { stock, price_mode, price_bdt, ...rest } = draft.value;
  run((shop, itemPath) =>
    updateWorkspace(shop, itemPath, {
      ...rest,
      price_mode,
      price_bdt: price_mode === 'quote' ? null : price_bdt,
      stock: stock === '' ? null : Number(stock),
      custom_fields: fields,
      field_revisions: fieldRevisions(fields),
      confirm_zero: itemZero.value,
      publish: approved.value,
    })
  );
}

const beforeVariant = computed(() =>
  item.value?.variants.find(row => row.id === variant.value.id)
);
function variantSummary(row) {
  if (!row) return '—';
  const options = Array.isArray(row.options) ? row.options : pairs(row.options);
  return [
    ...options.map(entry => labelFor(entry.key) + ' ' + entry.value),
    row.price_bdt || t('PLUGENT_DETAILS.inherit'),
    row.stock ?? t('PLUGENT_DETAILS.unknown'),
  ].join(' / ');
}
function saveVariant() {
  if (item.value.status === 'visible' && !variantApproved.value) return;
  if (zeroPrice(variant.value.price_bdt) && !optionZero.value) return;
  const { id, options, price_bdt, stock, revision } = variant.value;
  const fields = toFields(options);
  if (!fields) return;
  const attributes = {
    options: fields,
    field_revisions: fieldRevisions(fields),
    confirm_zero: optionZero.value,
    publish: variantApproved.value,
    price_bdt: price_bdt || null,
    stock: stock === '' ? null : Number(stock),
  };
  run((shop, itemPath) =>
    id
      ? updateWorkspace(shop, `${itemPath}/variants/${id}`, {
          ...attributes,
          revision,
        })
      : createWorkspaceRecord(shop, `${itemPath}/variants`, attributes)
  );
}

function editVariant(row) {
  variant.value = {
    ...row,
    options: pairs(row.options),
    price_bdt: row.price_bdt || '',
    stock: row.stock ?? '',
  };
}

const removeVariant = row =>
  run((shop, itemPath) =>
    deleteWorkspaceRecord(shop, `${itemPath}/variants/${row.id}`, {
      revision: row.revision,
    })
  );
const archive = () =>
  run(
    (shop, itemPath) =>
      deleteWorkspaceRecord(shop, itemPath, { revision: draft.value.revision }),
    false
  );

watch([accountId, itemId, isAdmin], reset, { immediate: true, flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
});
const emptyValue = '—';
const separator = '·';
const fraction = '/';
const countLabel = count => '(' + count + ')';
</script>

<template>
  <main
    v-if="isAdmin"
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 mb-20 md:mb-0 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-5xl space-y-7">
      <RouterLink
        class="text-sm text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :to="accountScopedRoute('plugent_catalogue')"
      >
        {{ t('PLUGENT_DETAILS.catalogue') }}
      </RouterLink>
      <button
        class="float-end min-h-11 text-n-brand"
        type="button"
        @click="locale = locale === 'bn' ? 'en' : 'bn'"
      >
        {{ text('বাংলা', 'English') }}
      </button>
      <h1 class="break-words text-2xl font-semibold tracking-tight">
        {{ item?.name || t('PLUGENT_DETAILS.title') }}
      </h1>
      <p v-if="loading" role="status">{{ t('PLUGENT_DETAILS.loading') }}</p>
      <div v-if="errorMessage" class="flex flex-wrap items-center gap-2">
        <p role="alert" class="break-words text-sm text-n-ruby-11">
          {{ errorMessage }}
        </p>
        <Button
          class="min-h-11"
          type="button"
          variant="ghost"
          :label="t('PLUGENT_DETAILS.reload')"
          @click="reset"
        />
      </div>
      <p v-if="message" role="status">{{ message }}</p>

      <details
        v-if="item"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-4 text-sm"
      >
        <summary class="cursor-pointer font-semibold">
          {{ text('What the AI can see', 'AI কী দেখতে পায়') }}
        </summary>
        <template v-if="item.published">
          <p>
            {{ text('Currently published', 'বর্তমানে প্রকাশিত') }}
            {{ separator }} {{ item.published.name }} {{ separator }}
            {{ item.published.sku }}
          </p>
          <p>
            {{
              item.published.price_bdt == null
                ? t('PLUGENT_CATALOGUE.quote')
                : '৳' + item.published.price_bdt
            }}
            {{ separator }} {{ stockLabel(item.published.stock_state) }}
          </p>
          <p class="break-words">
            {{ item.published.category }} {{ item.published.description }}
          </p>
          <dl class="grid grid-cols-2 gap-2 break-words">
            <template v-for="field in item.published.fields" :key="field.label">
              <dt>{{ field.label }}</dt>
              <dd>{{ field.value }}</dd>
            </template>
          </dl>
          <p
            v-for="option in item.published.variants"
            :key="option.id"
            class="break-words"
          >
            {{ option.options.map(o => o.label + ' · ' + o.value).join(' / ') }}
            {{ separator }}
            {{
              option.price_bdt ??
              item.published.price_bdt ??
              t('PLUGENT_CATALOGUE.quote')
            }}
            {{ separator }} {{ stockLabel(option.stock_state) }}
          </p>
        </template>
        <p v-else>
          {{
            text(
              'This item is not in the published catalogue.',
              'প্রকাশিত ক্যাটালগে এই পণ্যটি নেই।'
            )
          }}
        </p>
        <div class="flex flex-wrap gap-4 text-n-brand">
          <RouterLink :to="accountScopedRoute('plugent_answer_preview')">
            {{ t('PLUGENT_IMPORT.review') }}
          </RouterLink>
          <RouterLink :to="accountScopedRoute('plugent_test_chat')">
            {{ text('Try in Test Chat', 'টেস্ট চ্যাটে দেখুন') }}
          </RouterLink>
        </div>
      </details>
      <details v-if="draft && isAdmin">
        <summary class="cursor-pointer text-n-brand">
          {{ t('PLUGENT_SETUP.shopFields') }}
        </summary>
        <ShopFields
          :key="accountId"
          :account-id="accountId"
          @updated="definitions = $event"
        />
      </details>
      <form
        v-if="draft"
        class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
        @submit.prevent="saveItem"
      >
        <fieldset
          :disabled="!isAdmin || busy"
          class="grid gap-3 sm:grid-cols-2"
        >
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.name') }}
            <input
              v-model="draft.name"
              :class="inputClass"
              maxlength="255"
              required
            />
          </label>
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.sku') }}
            <input v-model="draft.sku" :class="inputClass" maxlength="80" />
          </label>
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.category') }}
            <input
              v-model="draft.category"
              :class="inputClass"
              maxlength="100"
            />
          </label>
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.status') }}
            <select v-model="draft.status" :class="inputClass">
              <option value="visible">
                {{ t('PLUGENT_DETAILS.visible') }}
              </option>
              <option value="hidden">{{ t('PLUGENT_DETAILS.hidden') }}</option>
            </select>
          </label>
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.priceMode') }}
            <select v-model="draft.price_mode" :class="inputClass">
              <option value="fixed">{{ t('PLUGENT_DETAILS.fixed') }}</option>
              <option value="quote">{{ t('PLUGENT_DETAILS.quote') }}</option>
            </select>
          </label>
          <label
            v-if="draft.price_mode === 'fixed'"
            class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.price') }}
            <input
              :value="draft.price_bdt"
              :class="inputClass"
              inputmode="decimal"
              pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              required
              @input="draft.price_bdt = normalizeDigits($event.target.value)"
            />
          </label>
          <label class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_DETAILS.stock') }}
            <input
              :value="draft.stock"
              :class="inputClass"
              inputmode="numeric"
              pattern="[0-9]{1,10}"
              @input="draft.stock = normalizeDigits($event.target.value)"
            />
          </label>
          <label class="grid gap-1 sm:col-span-2">
            {{ t('PLUGENT_DETAILS.description') }}
            <textarea
              v-model="draft.description"
              :class="inputClass"
              maxlength="4000"
              rows="3"
            />
          </label>
          <div class="space-y-2 sm:col-span-2">
            <h2 class="font-semibold">
              {{ text('Details', 'বিবরণ') }} {{ separator }}
              {{ custom.length }} {{ fraction }}
              {{ item.detail_limit }}
            </h2>
            <input
              v-if="custom.length > 6"
              v-model="detailSearch"
              type="search"
              :class="inputClass"
              :aria-label="text('Find a detail', 'তথ্য খুঁজুন')"
              :placeholder="text('Find a detail', 'তথ্য খুঁজুন')"
            />
          </div>
          <div
            v-for="(row, index) in custom"
            v-show="
              !row.key ||
              custom.length <= 6 ||
              [labelFor(row.key), row.value]
                .join(' ')
                .toLowerCase()
                .includes(detailSearch.trim().toLowerCase())
            "
            :key="index"
            class="grid gap-2 sm:col-span-2 sm:grid-cols-2"
          >
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.fieldName') }}
              <select v-model="row.key" :class="inputClass" required>
                <option
                  v-if="
                    row.key &&
                    !eligible('attribute').some(f => f.storage_key === row.key)
                  "
                  :value="row.key"
                >
                  {{ labelFor(row.key) }}
                </option>
                <option
                  v-for="field in eligible('attribute')"
                  :key="field.id"
                  :value="field.storage_key"
                >
                  {{ field.definition.label }} {{ field.definition.unit }}
                  {{ separator }}
                  {{ tm('PLUGENT_SETUP')[field.publication] }}
                </option>
              </select>
            </label>
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.fieldValue') }}
              <select
                v-if="definitionFor(row.key)?.definition.type === 'boolean'"
                v-model="row.value"
                :class="inputClass"
              >
                <option value="">{{ emptyValue }}</option>
                <option :value="true">{{ t('PLUGENT_DETAILS.yes') }}</option>
                <option :value="false">{{ t('PLUGENT_DETAILS.no') }}</option>
              </select>
              <select
                v-else-if="definitionFor(row.key)?.definition.type === 'choice'"
                v-model="row.value"
                :class="inputClass"
              >
                <option value="">{{ emptyValue }}</option>
                <option
                  v-for="choice in definitionFor(row.key).definition.choices"
                  :key="choice"
                >
                  {{ choice }}
                </option>
              </select>
              <input
                v-else
                v-model="row.value"
                :class="inputClass"
                maxlength="500"
              />
            </label>
            <Button
              v-if="isAdmin"
              class="min-h-11"
              type="button"
              variant="ghost"
              :label="t('PLUGENT_DETAILS.removeField')"
              @click="custom.splice(index, 1)"
            />
          </div>
          <label
            v-if="draft.price_mode === 'fixed' && zeroPrice(draft.price_bdt)"
          >
            <input v-model="itemZero" type="checkbox" required />
            {{ t('PLUGENT_DETAILS.confirmZero') }}
          </label>
          <div
            v-if="isAdmin && draft.status === 'visible'"
            class="space-y-2 sm:col-span-2"
          >
            <p v-for="(change, index) in diff" :key="index">
              {{ t('PLUGENT_DETAILS.change', change) }}
            </p>
            <label>
              <input v-model="approved" type="checkbox" required />
              {{ t('PLUGENT_DETAILS.approve') }}
            </label>
          </div>
        </fieldset>
        <div v-if="isAdmin" class="flex flex-wrap gap-2">
          <Button
            class="min-h-11"
            type="submit"
            :disabled="busy"
            :label="t('PLUGENT_DETAILS.save')"
          />
          <Button
            class="min-h-11"
            type="button"
            variant="ghost"
            :disabled="busy || custom.length >= item.detail_limit"
            :label="t('PLUGENT_DETAILS.addField')"
            @click="custom.push(newOption())"
          />
        </div>
      </form>

      <details
        v-if="item"
        :open="item.variants.length > 0"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <summary class="cursor-pointer font-semibold">
          {{ text('Options', 'বিকল্প') }} {{ countLabel(item.variants.length) }}
        </summary>
        <ul v-if="item.variants.length" class="space-y-2">
          <li
            v-for="row in item.variants"
            :key="row.id"
            class="flex flex-wrap items-center gap-2"
          >
            <span class="break-words">{{
              Object.values(row.options).join(' / ')
            }}</span>
            <span v-if="row.price_bdt !== null">{{
              t('PLUGENT_DETAILS.overridePrice', { price: row.price_bdt })
            }}</span>
            <span v-if="row.stock !== null">{{
              t('PLUGENT_DETAILS.overrideStock', { stock: row.stock })
            }}</span>
            <Button
              v-if="isAdmin"
              class="min-h-11"
              type="button"
              variant="ghost"
              :disabled="busy"
              :label="t('PLUGENT_DETAILS.editVariant')"
              @click="editVariant(row)"
            />
            <Button
              v-if="isAdmin"
              class="min-h-11"
              type="button"
              variant="ghost"
              :disabled="busy"
              :label="t('PLUGENT_DETAILS.removeVariant')"
              @click="removeVariant(row)"
            />
          </li>
        </ul>
        <p>{{ t('PLUGENT_DETAILS.variantLimit') }}</p>
        <form
          v-if="isAdmin && (variant.id || item.variants.length < 50)"
          class="space-y-3"
          @submit.prevent="saveVariant"
        >
          <label v-if="zeroPrice(variant.price_bdt)">
            <input v-model="optionZero" type="checkbox" required />
            {{ t('PLUGENT_DETAILS.confirmZero') }}
          </label>

          <p v-if="item.status === 'visible'">
            {{
              t('PLUGENT_DETAILS.change', {
                label: t('PLUGENT_DETAILS.variants'),
                before: variantSummary(beforeVariant),
                after: variantSummary(variant),
              })
            }}
          </p>
          <label v-if="item.status === 'visible'">
            <input v-model="variantApproved" type="checkbox" required />
            {{ t('PLUGENT_DETAILS.approve') }}
          </label>

          <div
            v-for="(option, index) in variant.options"
            :key="index"
            class="grid gap-2 sm:grid-cols-2"
          >
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.option') }}
              <select v-model="option.key" :class="inputClass" required>
                <option
                  v-if="
                    option.key &&
                    !eligible('axis').some(f => f.storage_key === option.key)
                  "
                  :value="option.key"
                >
                  {{ labelFor(option.key) }}
                </option>
                <option
                  v-for="field in eligible('axis')"
                  :key="field.id"
                  :value="field.storage_key"
                >
                  {{ field.definition.label }} {{ field.definition.unit }}
                  {{ separator }}
                  {{ tm('PLUGENT_SETUP')[field.publication] }}
                </option>
              </select>
            </label>
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.optionValue') }}
              <input
                v-model="option.value"
                :class="inputClass"
                maxlength="80"
                required
              />
            </label>
            <Button
              v-if="variant.options.length > 1"
              class="min-h-11"
              type="button"
              variant="ghost"
              :label="t('PLUGENT_DETAILS.removeOption')"
              @click="variant.options.splice(index, 1)"
            />
          </div>
          <div class="grid gap-2 sm:grid-cols-2">
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.variantPrice') }}
              <input
                :value="variant.price_bdt"
                :class="inputClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
                @input="
                  variant.price_bdt = normalizeDigits($event.target.value)
                "
              />
            </label>
            <label
              class="grid min-w-0 gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.variantStock') }}
              <input
                :value="variant.stock"
                :class="inputClass"
                inputmode="numeric"
                pattern="[0-9]{1,10}"
                @input="variant.stock = normalizeDigits($event.target.value)"
              />
            </label>
          </div>
          <div class="flex flex-wrap gap-2">
            <Button
              class="min-h-11"
              type="submit"
              :disabled="busy"
              :label="
                variant.id
                  ? t('PLUGENT_DETAILS.saveVariant')
                  : t('PLUGENT_DETAILS.addVariant')
              "
            />
            <Button
              class="min-h-11"
              type="button"
              variant="ghost"
              :disabled="busy || variant.options.length >= 6"
              :label="t('PLUGENT_DETAILS.addOption')"
              @click="variant.options.push(newOption())"
            />
            <Button
              v-if="variant.id"
              class="min-h-11"
              type="button"
              variant="ghost"
              :label="t('PLUGENT_DETAILS.cancel')"
              @click="variant = newVariant()"
            />
          </div>
        </form>
      </details>
      <section v-if="item && isAdmin" class="space-y-2">
        <Button
          v-if="!willArchive"
          class="min-h-11"
          type="button"
          color="ruby"
          variant="ghost"
          :disabled="busy"
          :label="t('PLUGENT_DETAILS.archive')"
          @click="willArchive = true"
        />
        <template v-else>
          <p>{{ t('PLUGENT_DETAILS.archiveHelp') }}</p>
          <Button
            class="min-h-11"
            type="button"
            color="ruby"
            :disabled="busy"
            :label="t('PLUGENT_DETAILS.confirmArchive')"
            @click="archive"
          />
          <Button
            class="min-h-11"
            type="button"
            variant="ghost"
            :disabled="busy"
            :label="t('PLUGENT_DETAILS.cancel')"
            @click="willArchive = false"
          />
        </template>
      </section>
    </div>
  </main>
  <p v-else role="status">{{ t('PLUGENT_CATALOGUE.errors.owner_required') }}</p>
</template>
