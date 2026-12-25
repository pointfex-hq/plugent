<script setup>
import { normalizeDigits } from './catalogueNumbers';
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePlugentLocale } from './usePlugentLocale';
import {
  workspaceCardClass,
  workspaceFieldClass,
  workspacePillActiveClass,
  workspacePillClass,
  workspaceSelectClass,
} from './workspaceStyles';
import CatalogueStatusBadge from './CatalogueStatusBadge.vue';
import { addCatalogueItem, listCatalogue } from './catalogueApi';

import { updateWorkspace } from './workspaceApi';
const { accountId, accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const { t, tm, locale } = usePlugentLocale();

const emptyForm = () => ({
  confirm_zero: false,
  kind: 'product',
  name: '',
  sku: '',
  price_mode: 'fixed',
  price_bdt: '',
  stock: '',
});

const items = ref([]);
const nextCursor = ref(null);
const form = ref(emptyForm());
const listError = ref('');
const saveError = ref('');
const saved = ref(false);
const loading = ref(false);
const saving = ref(false);
let generation = 0;

function errorKey(error) {
  return error.response?.data?.error?.code || 'unavailable';
}
function errorMessage(code) {
  return (
    tm('PLUGENT_CATALOGUE.errors')[code] ||
    t('PLUGENT_CATALOGUE.errors.unavailable')
  );
}

const query = ref('');
const status = ref('');
const category = ref('');
const filters = ref({});
const labels = ref({});
const selected = ref([]);
const pending = ref(false);
const privateCount = ref(0);
const limit = ref(30);
const edit = ref(null);
const editing = ref(false);
const quickError = ref('');
const quickSaved = ref('');
const text = (en, bn) => (locale.value === 'bn' ? bn : en);
const valueOf = (item, key) => item.custom_fields?.[key] ?? '';
const label = key => labels.value[key] || key.replaceAll('_', ' ');
const categories = computed(() =>
  [...new Set(items.value.map(i => i.category).filter(Boolean))].sort()
);
const options = computed(() => {
  const fields = new Map();
  items.value.forEach(item =>
    Object.entries(item.custom_fields || {}).forEach(([key, value]) => {
      if (
        value === null ||
        typeof value === 'object' ||
        (key.startsWith('f_') && !labels.value[key])
      )
        return;
      if (!fields.has(key)) fields.set(key, new Set());
      fields.get(key).add(String(value));
    })
  );
  return [...fields].map(([key, values]) => ({
    key,
    values: [...values].sort(),
  }));
});
const facets = computed(() =>
  options.value.filter(
    f =>
      f.values.length > 1 &&
      f.values.length <= 12 &&
      f.values.every(v => v.length <= 45)
  )
);
const summary = computed(() => {
  let visible = 0;
  let inStock = 0;
  let lowStock = 0;
  let outOfStock = 0;
  items.value.forEach(item => {
    if (item.status === 'visible') visible += 1;
    if (item.stock === 0) outOfStock += 1;
    else if (item.stock > 0) {
      inStock += 1;
      if (item.stock <= 3) lowStock += 1;
    }
  });
  return {
    total: items.value.length,
    visible,
    inStock,
    lowStock,
    outOfStock,
  };
});

const statusPills = computed(() => [
  { value: '', label: text('All items', 'সব পণ্য') },
  { value: 'in', label: text('In stock', 'মজুত আছে') },
  { value: 'out', label: text('Out of stock', 'মজুত নেই') },
  { value: 'visible', label: t('PLUGENT_DETAILS.visible') },
  { value: 'hidden', label: t('PLUGENT_DETAILS.hidden') },
]);

const matches = computed(() => {
  const q = query.value.trim().toLowerCase();
  return items.value.filter(i => {
    if (status.value === 'hidden' && i.status !== 'hidden') return false;
    if (status.value === 'visible' && i.status !== 'visible') return false;
    if (status.value === 'out' && i.stock !== 0) return false;
    if (status.value === 'in' && !(i.stock > 0)) return false;
    if (category.value && i.category !== category.value) return false;
    if (
      !Object.entries(filters.value).every(
        ([k, v]) => !v || String(valueOf(i, k)) === v
      )
    )
      return false;
    return (
      !q ||
      [i.name, i.sku, i.category, ...Object.values(i.custom_fields || {})].some(
        v =>
          String(v ?? '')
            .toLowerCase()
            .includes(q)
      )
    );
  });
});
watch(
  [query, status, category, filters],
  () => {
    limit.value = 30;
  },
  { deep: true }
);
async function refresh(cursor = null) {
  const shop = accountId.value;
  generation += 1;
  const requestGeneration = generation;
  loading.value = true;
  listError.value = '';

  try {
    do {
      // Each next cursor comes from the preceding page.
      // eslint-disable-next-line no-await-in-loop
      const { data } = await listCatalogue(shop, cursor);
      if (requestGeneration !== generation) return;
      items.value = cursor ? [...items.value, ...data.data] : data.data;
      if (!cursor) {
        labels.value = data.meta.labels || {};
        pending.value = !!data.meta.pending;
        privateCount.value = data.meta.private_count || 0;
      }
      nextCursor.value = data.meta.next_cursor;
      cursor = nextCursor.value;
    } while (cursor);
    selected.value = options.value.slice(0, 2).map(f => f.key);
  } catch (error) {
    if (requestGeneration === generation) listError.value = errorKey(error);
  } finally {
    if (requestGeneration === generation) loading.value = false;
  }
}

async function save() {
  if (!isAdmin.value || saving.value) return;

  const shop = accountId.value;
  const requestGeneration = generation;
  const { kind, name, sku, price_mode, price_bdt, stock } = form.value;
  if (
    price_mode === 'fixed' &&
    Number(price_bdt) === 0 &&
    !form.value.confirm_zero
  )
    return;
  saving.value = true;
  saveError.value = '';
  saved.value = false;
  try {
    await addCatalogueItem(shop, {
      status: 'hidden',
      confirm_zero: form.value.confirm_zero,
      kind,
      name: name.trim(),
      sku: sku.trim() || null,
      price_mode,
      price_bdt: price_mode === 'fixed' ? price_bdt.trim() : null,
      stock: stock === '' ? null : Number(stock),
    });
    if (requestGeneration !== generation) return;
    form.value = emptyForm();
    saved.value = true;
    await refresh();
  } catch (error) {
    if (requestGeneration === generation) saveError.value = errorKey(error);
  } finally {
    if (shop === accountId.value) saving.value = false;
  }
}

const fieldClass = workspaceFieldClass;
function clearFilters() {
  query.value = '';
  status.value = '';
  category.value = '';
  filters.value = {};
}
function begin(item) {
  quickSaved.value = '';
  edit.value = {
    ...item,
    price_bdt: item.price_bdt ?? '',
    stock: item.stock ?? '',
    confirm_zero: false,
  };
  quickError.value = '';
}
async function saveQuick() {
  if (editing.value || !isAdmin.value || !edit.value) return;
  const original = edit.value;
  const token = generation;
  editing.value = true;
  quickError.value = '';
  try {
    const body = {
      revision: original.revision,
      publish: original.status === 'visible',
      stock: original.stock === '' ? null : Number(original.stock),
    };
    if (original.price_mode === 'fixed') {
      body.price_bdt = original.price_bdt.trim();
      body.confirm_zero = original.confirm_zero;
    }
    const { data } = await updateWorkspace(
      accountId.value,
      'catalogue/' + original.id,
      body
    );
    if (token !== generation) return;
    const row = items.value.find(i => i.id === original.id);
    if (row)
      Object.assign(row, {
        price_bdt: data.data.price_bdt,
        stock: data.data.stock,
        revision: data.data.revision,
      });
    pending.value = true;
    quickSaved.value = original.name;
    edit.value = null;
  } catch {
    if (token === generation)
      quickError.value = text(
        'Could not save. Refresh and check the latest values.',
        'সংরক্ষণ হয়নি। রিফ্রেশ করে সর্বশেষ তথ্য দেখুন।'
      );
  } finally {
    if (token === generation) editing.value = false;
  }
}
watch(
  [accountId, isAdmin],
  () => {
    generation += 1;
    items.value = [];
    quickSaved.value = '';
    clearFilters();
    selected.value = [];
    labels.value = {};
    pending.value = false;
    editing.value = false;
    privateCount.value = 0;
    edit.value = null;
    nextCursor.value = null;
    form.value = emptyForm();
    saveError.value = '';
    saved.value = false;
    saving.value = false;
    loading.value = false;
    listError.value = '';
    if (isAdmin.value) refresh();
  },
  { immediate: true, flush: 'sync' }
);

onBeforeUnmount(() => {
  generation += 1;
});
const emptyValue = '—';
const separator = '·';
const fraction = '/';
</script>

<template>
  <main
    v-if="isAdmin"
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 mb-20 md:mb-0 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-6xl space-y-7">
      <header
        class="flex flex-wrap items-center justify-between gap-4 rounded-2xl border border-n-weak bg-n-solid-1 p-5 shadow-sm sm:p-6"
      >
        <div class="min-w-0 space-y-1">
          <h1 class="text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ t('PLUGENT_CATALOGUE.title') }}
          </h1>
          <p class="text-sm text-n-slate-11">
            {{ t('PLUGENT_CATALOGUE.description') }}
          </p>
        </div>
        <div class="flex flex-wrap items-end gap-3">
          <label class="grid gap-1 text-xs font-medium text-n-slate-11">
            {{ t('PLUGENT_CATALOGUE.language') }}
            <select v-model="locale" :class="workspaceSelectClass" class="w-32">
              <option value="en">
                {{ t('PLUGENT_CATALOGUE.languageEnglish') }}
              </option>
              <option value="bn" lang="bn">
                {{ t('PLUGENT_CATALOGUE.languageBangla') }}
              </option>
            </select>
          </label>
          <RouterLink
            v-if="isAdmin"
            class="inline-flex min-h-11 items-center rounded-lg bg-n-brand px-4 py-2.5 text-sm font-medium text-white shadow-sm transition hover:opacity-95 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :to="accountScopedRoute('plugent_catalogue_import')"
          >
            {{ t('PLUGENT_IMPORT.title') }}
          </RouterLink>
        </div>
      </header>

      <section
        v-if="items.length"
        data-testid="catalogue-kpi-strip"
        class="grid grid-cols-2 gap-3 sm:grid-cols-4"
      >
        <div :class="workspaceCardClass" class="p-4">
          <p class="text-xs font-medium text-n-slate-11">
            {{ text('Total items', 'মোট পণ্য') }}
          </p>
          <p class="mt-1 text-2xl font-semibold text-n-slate-12">
            {{ summary.total }}
          </p>
        </div>
        <div :class="workspaceCardClass" class="p-4">
          <p class="text-xs font-medium text-n-slate-11">
            {{ text('Visible live', 'দৃশ্যমান') }}
          </p>
          <p class="mt-1 text-2xl font-semibold text-emerald-700 dark:text-emerald-400">
            {{ summary.visible }}
          </p>
        </div>
        <div :class="workspaceCardClass" class="p-4">
          <p class="text-xs font-medium text-n-slate-11">
            {{ text('Low stock (≤ 3)', 'কম মজুত (≤ ৩)') }}
          </p>
          <p class="mt-1 text-2xl font-semibold text-amber-700 dark:text-amber-400">
            {{ summary.lowStock }}
          </p>
        </div>
        <div :class="workspaceCardClass" class="p-4">
          <p class="text-xs font-medium text-n-slate-11">
            {{ text('Out of stock', 'মজুত নেই') }}
          </p>
          <p class="mt-1 text-2xl font-semibold text-rose-700 dark:text-rose-400">
            {{ summary.outOfStock }}
          </p>
        </div>
      </section>

      <details class="rounded-xl border border-n-weak bg-n-solid-1">
        <summary class="cursor-pointer p-3 text-sm font-medium text-n-brand">
          {{ t('PLUGENT_CATALOGUE.newItem') }}
        </summary>
        <form
          v-if="isAdmin"
          class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
          @submit.prevent="save"
        >
          <h2 class="text-base font-semibold text-n-slate-12">
            {{ t('PLUGENT_CATALOGUE.newItem') }}
          </h2>
          <div class="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_CATALOGUE.name') }}
              <input
                v-model="form.name"
                :class="fieldClass"
                required
                maxlength="255"
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_CATALOGUE.sku') }}
              <input v-model="form.sku" :class="fieldClass" maxlength="80" />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_CATALOGUE.kind') }}
              <select v-model="form.kind" :class="fieldClass">
                <option value="product">
                  {{ t('PLUGENT_CATALOGUE.product') }}
                </option>
                <option value="service">
                  {{ t('PLUGENT_CATALOGUE.service') }}
                </option>
              </select>
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_CATALOGUE.priceMode') }}
              <select v-model="form.price_mode" :class="fieldClass">
                <option value="fixed">
                  {{ t('PLUGENT_CATALOGUE.fixed') }}
                </option>
                <option value="quote">
                  {{ t('PLUGENT_CATALOGUE.quote') }}
                </option>
              </select>
            </label>
            <label
              v-if="form.price_mode === 'fixed'"
              class="grid gap-2 text-sm font-medium text-n-slate-11"
            >
              {{ t('PLUGENT_CATALOGUE.price') }}
              <input
                :value="form.price_bdt"
                :class="fieldClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
                required
                @input="form.price_bdt = normalizeDigits($event.target.value)"
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_CATALOGUE.stock') }}
              <input
                :value="form.stock"
                :class="fieldClass"
                inputmode="numeric"
                pattern="[0-9]{1,10}"
                @input="form.stock = normalizeDigits($event.target.value)"
              />
            </label>
          </div>
          <p>{{ t('PLUGENT_DETAILS.newDraft') }}</p>
          <label
            v-if="
              form.price_mode === 'fixed' &&
              form.price_bdt &&
              Number(form.price_bdt) === 0
            "
          >
            <input
              v-model="form.confirm_zero"
              name="confirm_zero"
              type="checkbox"
              required
            />
            {{ t('PLUGENT_DETAILS.confirmZero') }}
          </label>
          <Button
            class="min-h-11"
            type="submit"
            :label="t('PLUGENT_CATALOGUE.save')"
            :is-loading="saving"
            :disabled="saving || loading || editing"
          />
          <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11">
            {{ errorMessage(saveError) }}
          </p>
          <p v-if="saved" role="status" class="text-sm text-n-slate-11">
            {{ t('PLUGENT_CATALOGUE.saved') }}
          </p>
        </form>
      </details>
      <div class="flex flex-wrap items-center gap-3 text-sm">
        <span
          v-if="quickSaved"
          role="status"
          class="min-w-0 break-words font-medium text-n-slate-12"
          >{{ quickSaved }} {{ separator }}
          {{ text('Draft saved', 'খসড়া সংরক্ষিত') }}
        </span>

        <span v-if="privateCount">
          {{ privateCount }}
          {{
            text(
              privateCount === 1 ? 'private field' : 'private fields',
              'ব্যক্তিগত তথ্যের কলাম'
            )
          }}
        </span>

        <span v-if="pending" role="status" class="font-medium">{{
          text('Changes awaiting publication', 'পরিবর্তন প্রকাশের অপেক্ষায়')
        }}</span>
        <RouterLink
          class="text-n-brand underline"
          :to="accountScopedRoute('plugent_answer_preview')"
        >
          {{ text('Review what the AI can see', 'AI কী দেখতে পায় দেখুন') }}
        </RouterLink>
      </div>
      <div class="flex flex-wrap items-center gap-2" role="group" :aria-label="text('Quick status filters', 'দ্রুত বাছাই')">
        <button
          v-for="pill in statusPills"
          :key="pill.value"
          type="button"
          :class="[
            workspacePillClass,
            status === pill.value ? workspacePillActiveClass : '',
          ]"
          :aria-pressed="status === pill.value"
          @click="status = pill.value"
        >
          {{ pill.label }}
        </button>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <input
          v-model="query"
          type="search"
          :placeholder="
            text('Search name, SKU or detail', 'নাম, SKU বা বিবরণ খুঁজুন')
          "
          :aria-label="text('Search catalogue', 'ক্যাটালগ খুঁজুন')"
          :class="fieldClass"
          class="flex-[2_1_16rem]"
        />
        <select
          v-model="status"
          :class="workspaceSelectClass"
          class="flex-[1_1_10rem]"
          :aria-label="text('Filter items', 'পণ্য বাছাই')"
        >
          <option value="">{{ text('All items', 'সব পণ্য') }}</option>
          <option value="in">{{ text('In stock', 'মজুত আছে') }}</option>
          <option value="out">{{ text('Out of stock', 'মজুত নেই') }}</option>
          <option value="visible">{{ t('PLUGENT_DETAILS.visible') }}</option>
          <option value="hidden">{{ t('PLUGENT_DETAILS.hidden') }}</option>
        </select>
        <select
          v-if="categories.length"
          v-model="category"
          :class="workspaceSelectClass"
          class="flex-[1_1_10rem]"
          :aria-label="t('PLUGENT_DETAILS.category')"
        >
          <option value="">{{ text('All categories', 'সব বিভাগ') }}</option>
          <option v-for="c in categories" :key="c">{{ c }}</option>
        </select>
        <button
          type="button"
          class="p-2 text-sm text-n-brand"
          @click="clearFilters"
        >
          {{ text('Clear', 'মুছুন') }}
        </button>
      </div>
      <details v-if="options.length" class="text-sm">
        <summary class="cursor-pointer font-medium text-n-brand">
          {{ text('Columns and filters', 'কলাম ও ফিল্টার') }} {{ separator }}
          {{ matches.length }} {{ fraction }} {{ items.length }}
        </summary>
        <p class="my-3">
          {{
            text(
              'Choose up to two extra columns',
              'অতিরিক্ত দুটি পর্যন্ত কলাম বাছুন'
            )
          }}
        </p>
        <div class="flex max-h-44 flex-wrap gap-4 overflow-auto">
          <label
            v-for="f in options"
            :key="f.key"
            class="flex min-h-11 min-w-0 items-center gap-2 break-words"
            ><input
              v-model="selected"
              type="checkbox"
              :value="f.key"
              :disabled="selected.length >= 2 && !selected.includes(f.key)"
            />
            {{ label(f.key) }}
          </label>
        </div>
        <div class="mt-4 grid gap-2 md:grid-cols-3">
          <label
            v-for="f in facets"
            :key="f.key"
            class="grid min-w-0 gap-2 break-words text-n-slate-12"
            >{{ label(f.key) }}
            <select v-model="filters[f.key]" :class="fieldClass">
              <option :value="undefined">{{ text('All', 'সব') }}</option>
              <option v-for="v in f.values" :key="v">{{ v }}</option>
            </select>
          </label>
        </div>
      </details>
      <form
        v-if="edit"
        ref="quick"
        tabindex="-1"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-4"
        @submit.prevent="saveQuick"
      >
        <h2 class="font-semibold">{{ edit.name }}</h2>
        <div class="grid gap-3 sm:grid-cols-2">
          <label v-if="edit.price_mode === 'fixed'">
            {{ t('PLUGENT_DETAILS.price') }}
            <input
              :value="edit.price_bdt"
              required
              :class="fieldClass"
              inputmode="decimal"
              pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              @input="edit.price_bdt = normalizeDigits($event.target.value)"
            />
          </label>
          <label>
            {{ t('PLUGENT_DETAILS.stock') }}
            <input
              :value="edit.stock"
              :class="fieldClass"
              inputmode="numeric"
              pattern="[0-9]{1,10}"
              @input="edit.stock = normalizeDigits($event.target.value)"
            />
          </label>
        </div>
        <label
          v-if="edit.price_mode === 'fixed' && Number(edit.price_bdt) === 0"
          class="block"
        >
          <input v-model="edit.confirm_zero" required type="checkbox" />
          {{ t('PLUGENT_DETAILS.confirmZero') }}
        </label>

        <p v-if="quickError" role="alert">{{ quickError }}</p>
        <Button
          type="submit"
          :disabled="editing"
          :label="text('Save draft changes', 'খসড়া সংরক্ষণ')"
        />
        <Button
          type="button"
          variant="ghost"
          :disabled="editing"
          :label="text('Cancel', 'বাতিল')"
          @click="edit = null"
        />
      </form>
      <section
        class="overflow-hidden rounded-xl border border-n-weak bg-n-solid-1"
      >
        <p v-if="listError" role="alert" class="p-4">
          {{ errorMessage(listError) }}
          <button @click="refresh()">{{ t('PLUGENT_CATALOGUE.retry') }}</button>
        </p>
        <p v-if="loading" role="status" class="p-4">
          {{ t('PLUGENT_CATALOGUE.loading') }}
        </p>
        <p v-else-if="!matches.length" class="p-4">
          {{
            items.length
              ? text('No matching items', 'কোনো পণ্য মেলেনি')
              : t('PLUGENT_CATALOGUE.empty')
          }}
        </p>
        <table
          v-if="matches.length"
          class="catalogue w-full text-start text-sm"
        >
          <thead>
            <tr>
              <th>{{ t('PLUGENT_CATALOGUE.name') }}</th>
              <th>{{ text('Price', 'দাম') }}</th>
              <th>{{ text('Stock', 'মজুত') }}</th>
              <th v-for="key in selected" :key="key">{{ label(key) }}</th>
              <th>{{ text('Visibility', 'দৃশ্যমানতা') }}</th>
              <th />
            </tr>
          </thead>
          <tbody>
            <tr v-for="row in matches.slice(0, limit)" :key="row.id">
              <td>
                <RouterLink
                  class="font-semibold text-n-brand"
                  :to="
                    accountScopedRoute('plugent_catalogue_details', {
                      itemId: row.id,
                    })
                  "
                >
                  {{ row.name }}
                </RouterLink>
                <span class="block text-xs text-n-slate-11">{{
                  row.sku || row.category
                }}</span>
              </td>
              <td :data-label="text('Price', 'দাম')">
                {{
                  row.price_bdt == null
                    ? t('PLUGENT_CATALOGUE.quote')
                    : '৳' + row.price_bdt
                }}
              </td>
              <td :data-label="text('Stock', 'মজুত')">
                <CatalogueStatusBadge
                  kind="stock"
                  :stock="row.stock"
                  :locale="locale"
                />
              </td>
              <td v-for="key in selected" :key="key" :data-label="label(key)">
                {{ valueOf(row, key) === '' ? emptyValue : valueOf(row, key) }}
              </td>
              <td :data-label="text('Visibility', 'দৃশ্যমানতা')">
                <CatalogueStatusBadge
                  kind="visibility"
                  :status="row.status"
                  :locale="locale"
                />
              </td>
              <td>
                <button
                  class="min-h-11 font-medium text-n-brand"
                  :disabled="loading || editing || saving"
                  @click="
                    begin(row);
                    $nextTick(() => $refs.quick?.focus());
                  "
                >
                  {{ text('Quick edit', 'দ্রুত সম্পাদনা') }}
                </button>
              </td>
            </tr>
          </tbody>
        </table>
        <Button
          v-if="matches.length > limit"
          class="m-3"
          :label="t('PLUGENT_CATALOGUE.more')"
          @click="limit += 30"
        />
      </section>
    </div>
  </main>
  <p v-else role="status">{{ t('PLUGENT_CATALOGUE.errors.owner_required') }}</p>
</template>

<style scoped>
.catalogue {
  table-layout: fixed;
}
.catalogue th,
.catalogue td {
  padding: 12px;
  text-align: start;
  overflow-wrap: anywhere;
}
.catalogue tr {
  border-bottom: 1px solid var(--color-border-weak, #dedede55);
}
.catalogue th {
  font-weight: 500;
  background: #8080800a;
}
@media (max-width: 980px) {
  .catalogue,
  .catalogue tbody,
  .catalogue tr,
  .catalogue td {
    display: block;
  }
  .catalogue thead {
    display: none;
  }
  .catalogue tr {
    padding: 12px;
  }
  .catalogue td {
    padding: 4px 6px;
    display: flex;
    gap: 12px;
    justify-content: space-between;
  }
  .catalogue td[data-label]::before {
    content: attr(data-label);
    opacity: 0.75;
  }
}
</style>
