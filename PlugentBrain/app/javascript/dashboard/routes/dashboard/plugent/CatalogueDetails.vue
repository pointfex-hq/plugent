<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useRouter } from 'vue-router';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass, workspaceFileClass } from './workspaceStyles';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import {
  createWorkspaceRecord,
  deleteWorkspaceRecord,
  getWorkspace,
  updateWorkspace,
} from './workspaceApi';

const { t } = usePlugentLocale();
const { accountId, accountScopedRoute, route } = useAccount();
const { isAdmin } = useAdmin();
const router = useRouter();
const itemId = computed(() => route.params.itemId);
const path = computed(() => `catalogue/${itemId.value}`);
const item = ref(null);
const draft = ref(null);
const custom = ref([]);
const pictures = ref([]);
const stagedFile = ref(null);
const error = ref('');
const message = ref('');
const loading = ref(true);
const busy = ref(false);
const willArchive = ref(false);
const newOption = () => ({ key: '', value: '' });
const newVariant = () => ({ options: [newOption()], price_bdt: '', stock: '' });
const variant = ref(newVariant());
const urls = new Set();
let generation = 0;

const inputClass = workspaceFieldClass;

function revokeImages() {
  urls.forEach(url => URL.revokeObjectURL(url));
  urls.clear();
  pictures.value = [];
}

function reportError(failure) {
  error.value =
    failure.response?.data?.error?.message || t('PLUGENT_DETAILS.failed');
}

function pairs(data) {
  return Object.entries(data).map(([key, value]) => ({
    key,
    value: String(value),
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
  revokeImages();
  try {
    const { data } = await getWorkspace(shop, itemPath);
    if (request !== generation) return;
    item.value = data.data;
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
      images,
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
    const loadedPictures = await Promise.all(
      images.map(async ({ id }) => {
        try {
          const reply = await getWorkspace(shop, `${itemPath}/media/${id}`, {
            responseType: 'blob',
          });
          if (request !== generation) return { id };
          const url = URL.createObjectURL(reply.data);
          urls.add(url);
          return { id, url };
        } catch {
          if (request === generation)
            error.value = t('PLUGENT_DETAILS.imageUnavailable');
          return { id };
        }
      })
    );
    if (request === generation) pictures.value = loadedPictures;
  } catch (failure) {
    if (request === generation) reportError(failure);
  } finally {
    if (request === generation) loading.value = false;
  }
}

function reset() {
  generation += 1;
  item.value = null;
  draft.value = null;
  variant.value = newVariant();
  stagedFile.value = null;
  willArchive.value = false;
  loading.value = true;
  busy.value = false;
  message.value = '';
  error.value = '';
  load(accountId.value, path.value, generation);
}

async function run(action, reload = true) {
  if (busy.value) return;
  const shop = accountId.value;
  const itemPath = path.value;
  const request = generation;
  busy.value = true;
  error.value = '';
  message.value = '';
  try {
    await action(shop, itemPath);
    if (request !== generation) return;
    variant.value = newVariant();
    stagedFile.value = null;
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
  const fields = toFields(custom.value);
  if (!fields) return;
  const { stock, price_mode, price_bdt, ...rest } = draft.value;
  run((shop, itemPath) =>
    updateWorkspace(shop, itemPath, {
      ...rest,
      price_mode,
      price_bdt: price_mode === 'quote' ? null : price_bdt,
      stock: stock === '' ? null : Number(stock),
      custom_fields: fields,
    })
  );
}

function saveVariant() {
  const { id, options, price_bdt, stock, revision } = variant.value;
  const fields = toFields(options);
  if (!fields) return;
  const attributes = {
    options: fields,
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

function upload() {
  if (!stagedFile.value) return;
  const body = new FormData();
  body.append('file', stagedFile.value);
  run((shop, itemPath) =>
    createWorkspaceRecord(shop, `${itemPath}/media`, body)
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

const removeImage = id =>
  run((shop, itemPath) =>
    deleteWorkspaceRecord(shop, `${itemPath}/media/${id}`)
  );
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

watch([accountId, itemId], reset, { immediate: true, flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
  revokeImages();
});
</script>

<template>
  <main
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 pb-24 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-5xl space-y-7">
      <RouterLink
        class="text-sm text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :to="accountScopedRoute('plugent_catalogue')"
      >
        {{ t('PLUGENT_DETAILS.catalogue') }}
      </RouterLink>
      <h1 class="break-words text-2xl font-semibold tracking-tight">
        {{ item?.name || t('PLUGENT_DETAILS.title') }}
      </h1>
      <p v-if="loading" role="status">{{ t('PLUGENT_DETAILS.loading') }}</p>
      <div v-if="error" class="flex flex-wrap items-center gap-2">
        <p role="alert" class="break-words text-sm text-n-ruby-11">
          {{ error }}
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

      <form
        v-if="draft"
        class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
        @submit.prevent="saveItem"
      >
        <fieldset
          :disabled="!isAdmin || busy"
          class="grid gap-3 sm:grid-cols-2"
        >
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.name') }}
            <input
              v-model="draft.name"
              :class="inputClass"
              maxlength="255"
              required
            />
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.sku') }}
            <input v-model="draft.sku" :class="inputClass" maxlength="80" />
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.category') }}
            <input
              v-model="draft.category"
              :class="inputClass"
              maxlength="100"
            />
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.status') }}
            <select v-model="draft.status" :class="inputClass">
              <option value="visible">
                {{ t('PLUGENT_DETAILS.visible') }}
              </option>
              <option value="hidden">{{ t('PLUGENT_DETAILS.hidden') }}</option>
            </select>
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.priceMode') }}
            <select v-model="draft.price_mode" :class="inputClass">
              <option value="fixed">{{ t('PLUGENT_DETAILS.fixed') }}</option>
              <option value="quote">{{ t('PLUGENT_DETAILS.quote') }}</option>
            </select>
          </label>
          <label
            v-if="draft.price_mode === 'fixed'"
            class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.price') }}
            <input
              v-model="draft.price_bdt"
              :class="inputClass"
              inputmode="decimal"
              pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              required
            />
          </label>
          <label class="grid gap-2 text-sm font-medium text-n-slate-11"
            >{{ t('PLUGENT_DETAILS.stock') }}
            <input
              v-model="draft.stock"
              :class="inputClass"
              inputmode="numeric"
              pattern="[0-9]{1,10}"
            />
          </label>
          <label class="grid gap-1 sm:col-span-2"
            >{{ t('PLUGENT_DETAILS.description') }}
            <textarea
              v-model="draft.description"
              :class="inputClass"
              maxlength="4000"
              rows="3"
            />
          </label>
          <div
            v-for="(row, index) in custom"
            :key="index"
            class="grid gap-2 sm:col-span-2 sm:grid-cols-2"
          >
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.fieldName') }}
              <input
                v-model="row.key"
                :class="inputClass"
                pattern="[a-z][a-z0-9_]{0,39}"
                required
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.fieldValue') }}
              <input v-model="row.value" :class="inputClass" maxlength="500" />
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
            :disabled="busy || custom.length >= 20"
            :label="t('PLUGENT_DETAILS.addField')"
            @click="custom.push(newOption())"
          />
        </div>
      </form>

      <section
        v-if="item"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ t('PLUGENT_DETAILS.variants') }}
        </h2>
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
        <form v-if="isAdmin" class="space-y-3" @submit.prevent="saveVariant">
          <div
            v-for="(option, index) in variant.options"
            :key="index"
            class="grid gap-2 sm:grid-cols-2"
          >
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.option') }}
              <input
                v-model="option.key"
                :class="inputClass"
                pattern="[a-z][a-z0-9_]{0,39}"
                required
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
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
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.variantPrice') }}
              <input
                v-model="variant.price_bdt"
                :class="inputClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11"
              >{{ t('PLUGENT_DETAILS.variantStock') }}
              <input
                v-model="variant.stock"
                :class="inputClass"
                inputmode="numeric"
                pattern="[0-9]{1,10}"
              />
            </label>
          </div>
          <div class="flex flex-wrap gap-2">
            <Button
              class="min-h-11"
              type="submit"
              :disabled="busy"
              :label="
                t(
                  variant.id
                    ? 'PLUGENT_DETAILS.saveVariant'
                    : 'PLUGENT_DETAILS.addVariant'
                )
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
      </section>

      <section
        v-if="item"
        class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ t('PLUGENT_DETAILS.images') }}
        </h2>
        <p
          v-if="item.readiness.includes('image_missing')"
          class="text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_DETAILS.imageMissing') }}
        </p>
        <ul v-if="pictures.length" class="grid gap-3 sm:grid-cols-2">
          <li v-for="picture in pictures" :key="picture.id" class="space-y-2">
            <img
              v-if="picture.url"
              :src="picture.url"
              :alt="t('PLUGENT_DETAILS.itemImage')"
              class="h-36 max-w-full rounded-lg object-contain"
            />
            <Button
              v-if="isAdmin"
              class="min-h-11"
              type="button"
              variant="ghost"
              :disabled="busy"
              :label="t('PLUGENT_DETAILS.removeImage')"
              @click="removeImage(picture.id)"
            />
          </li>
        </ul>
        <form
          v-if="isAdmin && pictures.length < 4"
          class="flex flex-wrap items-end gap-2"
          @submit.prevent="upload"
        >
          <label class="grid min-w-0 gap-1">
            {{ t('PLUGENT_DETAILS.chooseImage') }}
            <input
              :key="item.id"
              class="max-w-full"
              type="file"
              :class="workspaceFileClass"
              accept="image/jpeg,image/png,image/webp"
              :disabled="busy"
              @change="stagedFile = $event.target.files?.[0]"
            />
          </label>
          <Button
            class="min-h-11"
            type="submit"
            :disabled="busy || !stagedFile"
            :label="t('PLUGENT_DETAILS.uploadImage')"
          />
        </form>
      </section>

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
</template>
