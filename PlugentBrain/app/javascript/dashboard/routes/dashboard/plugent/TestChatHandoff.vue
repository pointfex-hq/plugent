<script setup>
import { computed } from 'vue';
import { handoffText } from './testChatHandoff';

const props = defineProps({
  handoff: { type: Object, default: null },
  locale: { type: String, default: 'en' },
});
const content = computed(() => handoffText(props.handoff, props.locale));
</script>

<template>
  <aside
    v-if="content"
    role="status"
    class="space-y-1 rounded-xl border border-n-amber-6 bg-n-amber-2 p-4 text-sm leading-6 text-n-amber-12"
  >
    <div class="font-semibold">{{ content.title }}</div>
    <p>{{ content.reason }}</p>
  </aside>
</template>
