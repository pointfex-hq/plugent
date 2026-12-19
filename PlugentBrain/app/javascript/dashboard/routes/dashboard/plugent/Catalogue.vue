<script setup>
import { onBeforeUnmount, ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';
import { addCatalogueItem, listCatalogue } from './catalogueApi';

const { accountId, accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const { t, te, locale } = usePlugentLocale();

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
  const code = error.response?.data?.error?.code;
  const key = `PLUGENT_CATALOGUE.errors.${code}`;
  return te(key) ? key : 'PLUGENT_CATALOGUE.errors.unavailable';
}

async function refresh(cursor = null) {
  const shop = accountId.value;
  const requestGeneration = generation;
  loading.value = true;
  listError.value = '';

  try {
    const { data } = await listCatalogue(shop, cursor);
    if (requestGeneration !== generation) return;
    items.value = cursor ? [...items.value, ...data.data] : data.data;
    nextCursor.value = data.meta.next_cursor;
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
    if (requestGeneration === generation) saving.value = false;
  }
}

watch(
  [accountId, isAdmin],
  () => {
    generation += 1;
    items.value = [];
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

const fieldClass = workspaceFieldClass;
</script>

<template>
  <main
    v-if="isAdmin"
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 pb-24 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-6xl space-y-7">
      <header class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 class="text-2xl font-semibold tracking-tight text-n-slate-12">
            {{ t('PLUGENT_CATALOGUE.title') }}
          </h1>
          <RouterLink
            v-if="isAdmin"
            class="text-sm text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :to="accountScopedRoute('plugent_catalogue_import')"
          >
            {{ t('PLUGENT_IMPORT.title') }}
          </RouterLink>
          <p class="mt-1 text-sm text-n-slate-11">
            {{ t('PLUGENT_CATALOGUE.description') }}
          </p>
        </div>
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_CATALOGUE.language') }}
          <select v-model="locale" :class="fieldClass">
            <option value="en">
              {{ t('PLUGENT_CATALOGUE.languageEnglish') }}
            </option>
            <option value="bn" lang="bn">
              {{ t('PLUGENT_CATALOGUE.languageBangla') }}
            </option>
          </select>
        </label>
      </header>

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
              <option value="fixed">{{ t('PLUGENT_CATALOGUE.fixed') }}</option>
              <option value="quote">{{ t('PLUGENT_CATALOGUE.quote') }}</option>
            </select>
          </label>
          <label
            v-if="form.price_mode === 'fixed'"
            class="grid gap-2 text-sm font-medium text-n-slate-11"
          >
            {{ t('PLUGENT_CATALOGUE.price') }}
            <input
              v-model="form.price_bdt"
              :class="fieldClass"
              inputmode="decimal"
              pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              required
            />
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11">
            {{ t('PLUGENT_CATALOGUE.stock') }}
            <input
              v-model="form.stock"
              :class="fieldClass"
              inputmode="numeric"
              pattern="[0-9]{1,10}"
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
          :disabled="saving"
        />
        <p v-if="saveError" role="alert" class="text-sm text-n-ruby-11">
          {{ t(saveError) }}
        </p>
        <p v-if="saved" role="status" class="text-sm text-n-slate-11">
          {{ t('PLUGENT_CATALOGUE.saved') }}
        </p>
      </form>
      <p v-else class="text-sm text-n-slate-11">
        {{ t('PLUGENT_CATALOGUE.readonly') }}
      </p>

      <section
        class="overflow-x-auto rounded-xl border border-n-weak bg-n-solid-1"
      >
        <p v-if="listError" role="alert" class="p-4 text-sm text-n-ruby-11">
          {{ t(listError) }}
          <Button
            class="min-h-11"
            variant="ghost"
            :label="t('PLUGENT_CATALOGUE.retry')"
            @click="refresh()"
          />
        </p>
        <p v-if="loading" role="status" class="p-4 text-sm text-n-slate-11">
          {{ t('PLUGENT_CATALOGUE.loading') }}
        </p>
        <p
          v-if="!items.length && !loading && !listError"
          class="p-4 text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_CATALOGUE.empty') }}
        </p>
        <table v-if="items.length" class="w-full text-sm text-n-slate-12">
          <thead
            class="border-b border-n-weak bg-n-alpha-1 text-xs font-medium text-n-slate-11"
          >
            <tr>
              <th scope="col" class="px-4 py-3 text-start">
                {{ t('PLUGENT_CATALOGUE.name') }}
              </th>
              <th scope="col" class="px-4 py-3 text-start">
                {{ t('PLUGENT_CATALOGUE.kind') }}
              </th>
              <th scope="col" class="px-4 py-3 text-start">
                {{ t('PLUGENT_CATALOGUE.price') }}
              </th>
              <th scope="col" class="px-4 py-3 text-start">
                {{ t('PLUGENT_CATALOGUE.stock') }}
              </th>
            </tr>
          </thead>
          <tbody class="divide-y divide-n-weak">
            <tr
              v-for="item in items"
              :key="item.id"
              class="transition-colors hover:bg-n-alpha-1"
            >
              <td class="px-5 py-4 tabular-nums">
                <RouterLink
                  class="font-medium text-n-slate-12 underline-offset-4 hover:text-n-brand hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                  :to="
                    accountScopedRoute('plugent_catalogue_details', {
                      itemId: item.id,
                    })
                  "
                >
                  {{ item.name }}
                </RouterLink>
                <span v-if="item.status === 'hidden'" class="block text-xs">{{
                  t('PLUGENT_CATALOGUE.hidden')
                }}</span>
                <span v-if="item.sku" class="block text-xs text-n-slate-11">{{
                  item.sku
                }}</span>
              </td>
              <td class="px-5 py-4 tabular-nums">
                {{ t(`PLUGENT_CATALOGUE.${item.kind}`) }}
              </td>
              <td class="px-5 py-4 tabular-nums">
                {{ item.price_bdt ?? t('PLUGENT_CATALOGUE.quote') }}
              </td>
              <td class="px-5 py-4 tabular-nums">
                {{ item.stock ?? t('PLUGENT_CATALOGUE.untracked') }}
              </td>
            </tr>
          </tbody>
        </table>
        <Button
          v-if="nextCursor"
          class="min-h-11 m-3"
          variant="ghost"
          :label="t('PLUGENT_CATALOGUE.more')"
          :disabled="loading"
          @click="refresh(nextCursor)"
        />
      </section>
    </div>
  </main>
</template>
