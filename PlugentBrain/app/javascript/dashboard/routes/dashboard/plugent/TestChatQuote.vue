<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';

const props = defineProps({
  quote: { type: Object, required: true },
  locale: { type: String, required: true },
  t: { type: Function, required: true },
  latest: Boolean,
  check: { type: String, default: '' },
});
defineEmits(['simulate']);
const expired = ref(false);
let timer;
watch(
  () => props.quote.expires_at,
  seconds => {
    clearTimeout(timer);
    const delay = seconds * 1000 - Date.now();
    expired.value = !Number.isFinite(delay) || delay <= 0;
    if (!expired.value) timer = setTimeout(() => (expired.value = true), delay);
  },
  { immediate: true }
);
onBeforeUnmount(() => clearTimeout(timer));
const status = computed(() => {
  if (!props.latest) return 'quotePrevious';
  if (expired.value) return 'quoteExpired';
  if (props.quote.state === 'offer') return 'quoteOffer';
  if (props.quote.state === 'delivery') return 'quoteDelivery';
  if (props.quote.state !== 'ready') return 'quoteBlocked';
  return props.check || 'quoteReady';
});
const amounts = [
  ['subtotal_bdt', 'quoteSubtotal'],
  ['discount_bdt', 'quoteDiscount'],
  ['delivery_fee_bdt', 'quoteFee'],
  ['total_bdt', 'quoteTotal'],
];
</script>

<template>
  <aside
    data-testid="quote-preview"
    class="min-w-0 space-y-2 rounded-xl border border-n-weak bg-n-alpha-1 p-4 text-sm leading-6 [overflow-wrap:anywhere]"
  >
    <h3 class="font-semibold">{{ t('PLUGENT_TEST_CHAT.quoteTitle') }}</h3>
    <p>{{ t('PLUGENT_TEST_CHAT.quoteNotice') }}</p>
    <template v-if="latest && !expired && status !== 'quoteBlocked'">
      <ul class="m-0 list-none space-y-2 p-0">
        <li v-for="(line, index) in quote.lines" :key="index">
          <strong>{{ line.name }}</strong> {{ line.sku }}
          {{ line.options?.join(' · ') }}
          <div>{{ line.quantity }} × ৳{{ line.unit_price_bdt }} = ৳{{ line.subtotal_bdt }}</div>
        </li>
      </ul>
      <p v-if="quote.location">{{ quote.location }}</p>
      <dl class="border-t border-n-weak pt-2">
        <template v-for="[field, label] in amounts" :key="field">
          <div v-if="quote[field] != null" class="flex flex-wrap justify-between gap-1">
            <dt>{{ t('PLUGENT_TEST_CHAT.' + label) }}</dt>
            <dd class="m-0 font-medium">৳{{ quote[field] }}</dd>
          </div>
        </template>
      </dl>
      <p class="text-xs">
        {{ t('PLUGENT_TEST_CHAT.quoteUntil', {
          time: new Date(quote.expires_at * 1000).toLocaleTimeString(locale === 'bn' ? 'bn-BD' : 'en-GB'),
        }) }}
      </p>
    </template>
    <p role="status">{{ t('PLUGENT_TEST_CHAT.' + status) }}</p>
    <button
      v-if="['quoteReady', 'quoteChecking', 'quoteRetry'].includes(status)"
      type="button"
      class="min-h-11 rounded-lg border border-n-weak px-3 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :disabled="status === 'quoteChecking'"
      @click="$emit('simulate')"
    >
      {{ t('PLUGENT_TEST_CHAT.simulate') }}
    </button>
  </aside>
</template>
