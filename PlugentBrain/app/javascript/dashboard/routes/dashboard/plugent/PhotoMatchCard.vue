<script setup>
import { ref, watch } from 'vue';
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
      const response = await getWorkspace(account, `catalogue/${item}/media/${image}`, {
        responseType: 'blob',
      });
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
  <li class="rounded-md border border-n-weak p-2">
    <img
      v-if="photoUrl"
      :src="photoUrl"
      :alt="card.name"
      class="mb-2 h-28 w-full rounded object-contain"
    />
    <p class="break-words font-medium">{{ card.name }}</p>
    <p v-if="card.sku" class="break-words text-sm">{{ card.sku }}</p>
    <p v-if="card.price_bdt !== null" class="text-sm">৳{{ card.price_bdt }}</p>
    <p v-if="card.stock !== null" class="text-sm">
      {{ t('PLUGENT_TEST_CHAT.stock', { count: card.stock }) }}
    </p>
    <button
      type="button"
      class="mt-1 text-sm text-n-blue-11 underline"
      @click="emit('choose', card.name.split(' / ')[0])"
    >
      {{ t('PLUGENT_TEST_CHAT.choose') }}
    </button>
  </li>
</template>
