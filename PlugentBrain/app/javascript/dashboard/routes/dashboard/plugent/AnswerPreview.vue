<script setup>
import { onBeforeUnmount, ref, watch } from 'vue';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { usePlugentLocale } from './usePlugentLocale';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';
import { workspaceFieldClass, workspaceSelectClass } from './workspaceStyles';

const { accountId, accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const { t, locale } = usePlugentLocale();
const published = ref({ items: [], knowledge: [] });
const owner = ref(null);
const cursors = ref({ next_item_cursor: null, next_knowledge_cursor: null });
const loading = ref(false);
const loadingMore = ref(false);
const error = ref('');
const sending = ref(false);
const notice = ref('');
let generation = 0;

async function publish() {
  const request = generation;
  const review = owner.value?.review;
  if (!review || sending.value) return;
  sending.value = true;
  try {
    await createWorkspaceRecord(accountId.value, 'answer_preview', { review });
    if (request === generation) notice.value = 'requested';
  } catch {
    if (request === generation) notice.value = 'conflict';
  } finally {
    if (request === generation) sending.value = false;
  }
}
const deliveryAreaLabels = {
  general: 'PLUGENT_ANSWER_PREVIEW.generalDelivery',
  inside_dhaka: 'PLUGENT_ANSWER_PREVIEW.insideDhaka',
  outside_dhaka: 'PLUGENT_ANSWER_PREVIEW.outsideDhaka',
};

function exampleReply(item) {
  const price =
    item.price_bdt ||
    t(
      item.price_mode === 'quote'
        ? 'PLUGENT_ANSWER_PREVIEW.quote'
        : 'PLUGENT_ANSWER_PREVIEW.unknown'
    );
  return t('PLUGENT_ANSWER_PREVIEW.exampleReply', {
    name: item.name,
    price,
    availability: t(`PLUGENT_ANSWER_PREVIEW.${item.stock_state}`),
  });
}

// Meaning search status from the owner summary: off, waiting for indexing, or up to date.
function meaningSearchStatus(status) {
  if (!status.enabled) return t('PLUGENT_ANSWER_PREVIEW.meaningSearchOff');
  const count = Number.isSafeInteger(status.waiting_count)
    ? status.waiting_count
    : 0;
  if (count > 0) {
    return t('PLUGENT_ANSWER_PREVIEW.meaningSearchWaiting', { count });
  }
  return t('PLUGENT_ANSWER_PREVIEW.meaningSearchReady');
}

function deliveryAreaLabel(area) {
  return t(deliveryAreaLabels[area] || deliveryAreaLabels.general);
}

function appendPage(first, next) {
  return {
    items: [...first.items, ...next.items],
    knowledge: [...first.knowledge, ...next.knowledge],
    delivery: next.delivery,
  };
}

async function load(more = '') {
  const request = generation;
  notice.value = '';
  const shop = accountId.value;
  const cursor =
    more === 'review'
      ? owner.value.continuation
      : more === 'items'
        ? cursors.value.next_item_cursor
        : cursors.value.next_knowledge_cursor;
  if (more && !cursor) return;
  if (more) loadingMore.value = true;
  else loading.value = true;
  error.value = '';
  try {
    const params =
      more === 'review'
        ? { continuation: cursor }
        : more
          ? { [more === 'items' ? 'item_cursor' : 'knowledge_cursor']: cursor }
          : {};
    const { data } = await getWorkspace(shop, 'answer_preview', { params });
    if (request !== generation) return;
    const snapshot = data.data;
    if (more === 'review') {
      if (!snapshot.owner.draft) throw new Error('stale');
      published.value = appendPage(published.value, snapshot.published);
      owner.value = {
        ...snapshot.owner,
        draft: appendPage(owner.value.draft, snapshot.owner.draft),
        details: {
          fields: [
            ...owner.value.details.fields,
            ...snapshot.owner.details.fields,
          ],
          scheduled: [
            ...owner.value.details.scheduled,
            ...snapshot.owner.details.scheduled,
          ],
        },
      };
      return;
    }
    published.value = more
      ? {
          ...published.value,
          [more]: [...published.value[more], ...snapshot.published[more]],
        }
      : snapshot.published;
    owner.value = snapshot.owner;
    if (snapshot.owner.draft) {
      cursors.value = {};
      return;
    }
    cursors.value = more
      ? {
          ...cursors.value,
          [more === 'items' ? 'next_item_cursor' : 'next_knowledge_cursor']:
            snapshot.meta[
              more === 'items' ? 'next_item_cursor' : 'next_knowledge_cursor'
            ],
        }
      : snapshot.meta;
  } catch {
    if (request === generation)
      error.value = t('PLUGENT_ANSWER_PREVIEW.failed');
  } finally {
    if (request === generation) {
      loading.value = false;
      loadingMore.value = false;
    }
  }
}

watch(
  [accountId, isAdmin],
  () => {
    generation += 1;
    published.value = { items: [], knowledge: [] };
    owner.value = null;
    notice.value = '';
    sending.value = false;
    cursors.value = { next_item_cursor: null, next_knowledge_cursor: null };
    if (isAdmin.value) load();
  },
  { immediate: true, flush: 'sync' }
);
onBeforeUnmount(() => {
  generation += 1;
});
</script>

<template>
  <main
    v-if="isAdmin"
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 mb-20 md:mb-0 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-6xl space-y-6">
      <header class="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 class="text-2xl font-semibold text-n-slate-12">
            {{ t('PLUGENT_ANSWER_PREVIEW.title') }}
          </h1>
          <p class="mt-1 text-sm text-n-slate-11">
            {{ t('PLUGENT_ANSWER_PREVIEW.description') }}
          </p>
        </div>
        <label class="grid gap-2 text-sm text-n-slate-11">
          {{ t('PLUGENT_ANSWER_PREVIEW.language') }}
          <select v-model="locale" :class="workspaceSelectClass" class="w-36">
            <option value="en">
              {{ t('PLUGENT_ANSWER_PREVIEW.english') }}
            </option>
            <option value="bn" lang="bn">
              {{ t('PLUGENT_ANSWER_PREVIEW.bangla') }}
            </option>
          </select>
        </label>
      </header>

      <section v-if="owner?.draft && !loading && !error" class="space-y-4">
        <div class="grid gap-4 md:grid-cols-2">
          <article
            v-for="(facts, label) in { published, draft: owner.draft }"
            :key="label"
            class="min-w-0 space-y-3 rounded-xl border border-n-weak p-4 text-sm text-n-slate-12 [overflow-wrap:anywhere]"
          >
            <h2 class="font-semibold">
              {{ t(`PLUGENT_ANSWER_PREVIEW.${label}`) }}
            </h2>
            <p
              v-if="
                !facts.items.length &&
                !facts.knowledge.length &&
                !facts.delivery
              "
            >
              {{ t('PLUGENT_ANSWER_PREVIEW.emptyFacts') }}
            </p>
            <div v-for="item in facts.items" :key="item.id">
              <strong>{{ item.name }} {{ item.sku }}</strong>
              <p>{{ exampleReply(item) }}</p>
              <p>{{ item.category }} {{ item.description }}</p>
              <p v-for="field in item.fields" :key="field.label">
                {{ field.label }} · {{ field.value }}
              </p>
              <p v-for="variant in item.variants" :key="variant.id">
                <span class="me-2">{{
                  variant.options
                    .map(option => `${option.label} · ${option.value}`)
                    .join(' / ')
                }}</span>
                {{ variant.price_bdt }}
                {{ t(`PLUGENT_ANSWER_PREVIEW.${variant.stock_state}`) }}
              </p>
            </div>
            <div v-for="entry in facts.knowledge" :key="entry.id">
              <strong>{{ entry.title }}</strong>
              <p>{{ entry.body }}</p>
              <p>{{ entry.conditions }} {{ entry.exceptions }}</p>
              <p>
                {{ entry.category }} {{ entry.catalogue_item_id }}
                {{ entry.variant_id }} {{ entry.topic_id }}
                {{ entry.starts_at }} {{ entry.expires_at }}
              </p>
            </div>
            <p v-for="(fee, area) in facts.delivery?.fees" :key="area">
              {{ deliveryAreaLabel(area) }} · {{ fee }}
            </p>
          </article>
        </div>
        <div
          v-if="owner.details"
          class="space-y-2 text-sm [overflow-wrap:anywhere]"
        >
          <p v-for="field in owner.details.fields" :key="field.id">
            <strong>{{ field.label }}</strong> · {{ field.meaning }}
            {{ field.aliases?.join(', ') }}
          </p>
          <p v-for="entry in owner.details.scheduled" :key="entry.id">
            <strong>{{ entry.title }}</strong> · {{ entry.starts_at }}
            {{ entry.expires_at }} · {{ entry.body }}
            {{ entry.catalogue_item_id }} {{ entry.variant_id }}
            {{ entry.topic_id }}
          </p>
        </div>
        <p v-if="notice" role="status">
          {{ t(`PLUGENT_ANSWER_PREVIEW.${notice}`) }}
        </p>
        <button
          v-else-if="owner.review"
          type="button"
          data-testid="publish"
          class="rounded-lg bg-n-brand px-4 py-2 text-white"
          :disabled="sending || loadingMore"
          @click="publish"
        >
          {{ t('PLUGENT_ANSWER_PREVIEW.publish') }}
        </button>
        <button
          v-else-if="owner.continuation"
          type="button"
          data-testid="next-review"
          class="rounded-lg border border-n-weak px-4 py-2"
          :disabled="loadingMore"
          @click="load('review')"
        >
          {{ t('PLUGENT_ANSWER_PREVIEW.more') }}
        </button>
        <p v-else>{{ t('PLUGENT_ANSWER_PREVIEW.incomplete') }}</p>
      </section>

      <button
        type="button"
        class="rounded-lg border border-n-weak px-4 py-2 text-sm text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :disabled="loading || loadingMore"
        @click="load()"
      >
        {{ t('PLUGENT_ANSWER_PREVIEW.refresh') }}
      </button>
      <p v-if="loading" role="status">
        {{ t('PLUGENT_ANSWER_PREVIEW.loading') }}
      </p>
      <p v-if="error" role="alert" class="text-ruby-9">{{ error }}</p>

      <template v-if="owner && !loading">
        <p class="text-sm font-medium text-n-brand">
          {{ t('PLUGENT_ANSWER_PREVIEW.current') }}
        </p>
        <section aria-labelledby="preview-products" class="space-y-3">
          <h2
            id="preview-products"
            class="text-lg font-semibold text-n-slate-12"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.products') }}
          </h2>
          <p v-if="!published.items.length" class="text-sm text-n-slate-11">
            {{ t('PLUGENT_ANSWER_PREVIEW.emptyProducts') }}
          </p>
          <div class="grid gap-3 md:grid-cols-2">
            <article
              v-for="item in published.items"
              :key="item.id"
              class="min-w-0 break-words rounded-xl border border-n-weak bg-n-solid-1 p-4"
            >
              <h3 class="font-semibold text-n-slate-12">
                {{ item.name }}
                <template v-if="item.sku"> ({{ item.sku }}) </template>
              </h3>
              <p
                v-if="item.description"
                class="mt-2 whitespace-pre-wrap text-sm text-n-slate-11"
              >
                {{ item.description }}
              </p>
              <dl
                class="mt-3 grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm"
              >
                <dt>{{ t('PLUGENT_ANSWER_PREVIEW.price') }}</dt>
                <dd>
                  {{
                    item.price_bdt ||
                    t(
                      item.price_mode === 'quote'
                        ? 'PLUGENT_ANSWER_PREVIEW.quote'
                        : 'PLUGENT_ANSWER_PREVIEW.unknown'
                    )
                  }}
                </dd>
                <dt>{{ t('PLUGENT_ANSWER_PREVIEW.availability') }}</dt>
                <dd>{{ t(`PLUGENT_ANSWER_PREVIEW.${item.stock_state}`) }}</dd>
                <div
                  v-for="(field, index) in item.fields"
                  :key="index"
                  class="contents"
                >
                  <dt>{{ field.label }}</dt>
                  <dd>{{ field.value }}</dd>
                </div>
              </dl>
              <p v-for="variant in item.variants" :key="variant.id">
                <span class="me-2">{{
                  variant.options
                    .map(option => `${option.label} · ${option.value}`)
                    .join(' / ')
                }}</span>
                {{ variant.price_bdt }}
                {{ t(`PLUGENT_ANSWER_PREVIEW.${variant.stock_state}`) }}
              </p>
              <div class="mt-3 rounded-lg bg-n-alpha-2 p-3">
                <p class="text-xs font-medium text-n-slate-11">
                  {{ t('PLUGENT_ANSWER_PREVIEW.example') }}
                </p>
                <p class="mt-1 text-sm text-n-slate-12">
                  {{ exampleReply(item) }}
                </p>
              </div>
              <p
                v-if="item.missing.length"
                class="mt-3 text-sm text-n-slate-11"
              >
                {{
                  t('PLUGENT_ANSWER_PREVIEW.missing', {
                    fields: item.missing
                      .map(field =>
                        t(
                          `PLUGENT_ANSWER_PREVIEW.${field === 'price' ? 'priceMissing' : field}`
                        )
                      )
                      .join(', '),
                  })
                }}
              </p>
              <RouterLink
                :to="
                  accountScopedRoute('plugent_catalogue_details', {
                    itemId: item.id,
                  })
                "
                class="mt-3 inline-block text-sm text-n-brand underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editItem') }}</RouterLink
              >
            </article>
          </div>
          <button
            v-if="cursors.next_item_cursor"
            type="button"
            class="text-sm text-n-brand underline"
            :disabled="loadingMore"
            @click="load('items')"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.more') }}
          </button>
        </section>

        <section aria-labelledby="preview-knowledge" class="space-y-3">
          <h2
            id="preview-knowledge"
            class="text-lg font-semibold text-n-slate-12"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.knowledge') }}
          </h2>
          <p v-if="!published.knowledge.length" class="text-sm text-n-slate-11">
            {{ t('PLUGENT_ANSWER_PREVIEW.emptyKnowledge') }}
          </p>
          <div class="grid gap-3 md:grid-cols-2">
            <article
              v-for="entry in published.knowledge"
              :key="entry.id"
              class="min-w-0 break-words rounded-xl border border-n-weak bg-n-solid-1 p-4"
            >
              <h3 class="font-semibold text-n-slate-12">{{ entry.title }}</h3>
              <p
                v-if="entry.catalogue_item_id"
                class="mt-1 text-xs text-n-slate-11"
              >
                {{
                  t('PLUGENT_ANSWER_PREVIEW.itemScope', {
                    id: entry.catalogue_item_id,
                  })
                }}
              </p>
              <p
                v-else-if="entry.category"
                class="mt-1 text-xs text-n-slate-11"
              >
                {{
                  t('PLUGENT_ANSWER_PREVIEW.categoryScope', {
                    category: entry.category,
                  })
                }}
              </p>
              <p class="mt-2 whitespace-pre-wrap text-sm text-n-slate-11">
                {{ entry.body }}
              </p>
              <p v-if="entry.expires_at" class="mt-2 text-xs text-n-slate-11">
                {{
                  t('PLUGENT_ANSWER_PREVIEW.validUntil', {
                    date: entry.expires_at,
                  })
                }}
              </p>
              <RouterLink
                :to="{
                  ...accountScopedRoute('plugent_setup'),
                  query: { knowledge_id: entry.id },
                  hash: '#knowledge-editor',
                }"
                class="mt-3 inline-block text-sm text-n-brand underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editKnowledge') }}</RouterLink
              >
            </article>
          </div>
          <button
            v-if="cursors.next_knowledge_cursor"
            type="button"
            class="text-sm text-n-brand underline"
            :disabled="loadingMore"
            @click="load('knowledge')"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.more') }}
          </button>
        </section>

        <section
          v-if="published.delivery"
          aria-labelledby="preview-delivery"
          class="space-y-3 rounded-xl border border-n-weak bg-n-solid-1 p-4"
        >
          <h2
            id="preview-delivery"
            class="text-lg font-semibold text-n-slate-12"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.delivery') }}
          </h2>
          <dl class="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1 text-sm">
            <template
              v-for="([area, fee], index) in Object.entries(
                published.delivery.fees
              )"
              :key="index"
            >
              <dt>{{ deliveryAreaLabel(area) }}</dt>
              <dd>{{ fee }}</dd>
            </template>
          </dl>
          <RouterLink
            :to="{
              ...accountScopedRoute('plugent_setup'),
              query: { section: 'settings' },
              hash: '#business-settings',
            }"
            class="inline-block text-sm text-n-brand underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            >{{ t('PLUGENT_ANSWER_PREVIEW.editDelivery') }}</RouterLink
          >
        </section>

        <section
          aria-labelledby="preview-gaps"
          class="rounded-xl border border-n-weak bg-n-solid-1 p-4"
        >
          <h2 id="preview-gaps" class="text-lg font-semibold text-n-slate-12">
            {{ t('PLUGENT_ANSWER_PREVIEW.gaps') }}
          </h2>
          <ul
            class="mt-2 list-inside list-disc space-y-1 text-sm text-n-slate-11"
          >
            <li v-for="area in owner.delivery_fee_gaps" :key="area">
              {{
                t(
                  {
                    general: 'PLUGENT_ANSWER_PREVIEW.deliveryFee',
                    inside_dhaka: 'PLUGENT_ANSWER_PREVIEW.insideDhakaFee',
                    outside_dhaka: 'PLUGENT_ANSWER_PREVIEW.outsideDhakaFee',
                  }[area]
                )
              }}
              <RouterLink
                :to="{
                  ...accountScopedRoute('plugent_setup'),
                  query: { section: 'settings' },
                  hash: '#business-settings',
                }"
                class="text-n-brand underline"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editDelivery') }}</RouterLink
              >
            </li>
            <li v-if="owner.hidden_item_count">
              {{
                t('PLUGENT_ANSWER_PREVIEW.hiddenItems', {
                  count: owner.hidden_item_count,
                })
              }}
              <RouterLink
                :to="accountScopedRoute('plugent_catalogue')"
                class="text-n-brand underline"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editItem') }}</RouterLink
              >
            </li>
            <li v-if="owner.unpublished_knowledge_count">
              {{
                t('PLUGENT_ANSWER_PREVIEW.privateKnowledge', {
                  count: owner.unpublished_knowledge_count,
                })
              }}
              <RouterLink
                :to="accountScopedRoute('plugent_setup')"
                class="text-n-brand underline"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editKnowledge') }}</RouterLink
              >
            </li>
            <li v-if="owner.unavailable_knowledge_count">
              {{
                t('PLUGENT_ANSWER_PREVIEW.unavailableKnowledge', {
                  count: owner.unavailable_knowledge_count,
                })
              }}
              <RouterLink
                :to="accountScopedRoute('plugent_setup')"
                class="text-n-brand underline"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editKnowledge') }}</RouterLink
              >
            </li>
            <li v-for="(topic, index) in owner.gaps" :key="`${topic}-${index}`">
              {{ t('PLUGENT_ANSWER_PREVIEW.openGap', { topic }) }}
              <RouterLink
                :to="accountScopedRoute('plugent_setup')"
                class="text-n-brand underline"
                >{{ t('PLUGENT_ANSWER_PREVIEW.editKnowledge') }}</RouterLink
              >
            </li>
          </ul>
          <p
            v-if="
              !owner.delivery_fee_gaps.length &&
              !owner.hidden_item_count &&
              !owner.unpublished_knowledge_count &&
              !owner.unavailable_knowledge_count &&
              !owner.gaps.length
            "
            class="mt-2 text-sm text-n-slate-11"
          >
            {{ t('PLUGENT_ANSWER_PREVIEW.noGaps') }}
          </p>
          <p
            v-if="owner.meaning_search"
            class="mt-2 text-sm text-n-slate-11"
            data-testid="meaning-search-status"
          >
            {{ meaningSearchStatus(owner.meaning_search) }}
          </p>
        </section>
      </template>
    </div>
  </main>
</template>
