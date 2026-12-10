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
    class="rounded-lg border border-n-weak bg-n-alpha-1 p-3 text-sm text-n-slate-12"
  >
    <div class="font-semibold">{{ content.title }}</div>
    <p>{{ content.reason }}</p>
  </aside>
</template>
