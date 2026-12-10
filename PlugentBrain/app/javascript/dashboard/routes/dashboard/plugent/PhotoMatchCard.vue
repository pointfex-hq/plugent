<script setup>
import { ref, watch } from 'vue';
import Button from 'dashboard/components-next/button/Button.vue';
import { getWorkspace } from './workspaceApi';
import { usePlugentLocale } from './usePlugentLocale';

const props = defineProps({
  accountId: { type: [Number, String], required: true },
  card: { type: Object, required: true },
});
const emit = defineEmits(['choose']);
const { t } = usePlugentLocale();
const photoUrl = ref('');

watch(
  () => [props.accountId, props.card.id, props.card.source?.reference_id],
  async ([account, item, image], _previous, onCleanup) => {
    let unused = false;
    let url = '';
    photoUrl.value = '';
    onCleanup(() => {
      unused = true;
      if (url) URL.revokeObjectURL(url);
    });
    if (!image) return;
    try {
      const response = await getWorkspace(
        account,
        `catalogue/${item}/media/${image}`,
        {
          responseType: 'blob',
        }
      );
      if (unused) return;
      url = URL.createObjectURL(response.data);
      photoUrl.value = url;
    } catch {
      // A removed or inaccessible reference leaves the textual candidate card.
    }
  },
  { immediate: true }
);
</script>

<template>
  <li class="min-w-0 space-y-2 rounded-xl bg-n-alpha-1 p-4">
    <img
      v-if="photoUrl"
      :src="photoUrl"
      :alt="card.name"
      class="mb-3 aspect-square w-full rounded-lg bg-n-solid-1 object-contain"
    />
    <p class="break-words text-sm font-semibold leading-6 text-n-slate-12">
      {{ card.name }}
    </p>
    <p v-if="card.sku" class="break-words text-xs text-n-slate-11">
      {{ card.sku }}
    </p>
    <p
      v-if="card.price_bdt !== null"
      class="text-base font-semibold tabular-nums text-n-slate-12"
    >
      {{ t('PLUGENT_TEST_CHAT.price', { amount: card.price_bdt }) }}
    </p>
    <p v-if="card.stock !== null" class="text-sm">
      {{ t('PLUGENT_TEST_CHAT.stock', { count: card.stock }) }}
    </p>
    <Button
      type="button"
      variant="outline"
      class="min-h-11 w-full"
      :label="t('PLUGENT_TEST_CHAT.choose')"
      @click="emit('choose', card.name.split(' / ')[0])"
    />
  </li>
</template>
