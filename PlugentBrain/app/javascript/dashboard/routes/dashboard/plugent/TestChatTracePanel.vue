<script setup>
import { computed } from 'vue';

const props = defineProps({
  turn: {
    type: Object,
    default: null,
  },
  locale: {
    type: String,
    default: 'en',
  },
});

const text = (en, bn) => (props.locale === 'bn' ? bn : en);

const toolEvents = computed(() => {
  const events = props.turn?.trace?.events;
  if (!Array.isArray(events)) return [];
  return events.filter(event => event?.type === 'tool_call');
});

const statusPill = computed(() => {
  if (!props.turn) return null;
  if (props.turn.outcome === 'safe_fallback') {
    return {
      label: text('Safe fallback', 'নিরাপদ বিকল্প উত্তর'),
      classes: 'border-amber-200 bg-amber-50 text-amber-800 dark:border-amber-900/50 dark:bg-amber-950/50 dark:text-amber-300',
    };
  }
  return {
    label: text('Read-only · Agentic', 'শুধু-পঠনযোগ্য · এজেন্টিক'),
    classes: 'border-emerald-200 bg-emerald-50 text-emerald-800 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300',
  };
});

function toolStatusClass(status) {
  if (status === 'ok') return 'text-emerald-700 dark:text-emerald-400';
  if (status === 'rejected' || status === 'error')
    return 'text-rose-700 dark:text-rose-400';
  return 'text-n-slate-11';
}
</script>

<template>
  <aside
    data-testid="live-trace-panel"
    class="rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-sm sm:p-5"
  >
    <div class="flex flex-wrap items-center justify-between gap-2 border-b border-n-weak pb-3">
      <div>
        <h2 class="text-sm font-semibold text-n-slate-12">
          {{ text('Live engine trace', 'লাইভ ইঞ্জিন ট্রেস') }}
        </h2>
        <p class="text-xs text-n-slate-11">
          {{
            text(
              'Latest turn diagnostics (unverified preview)',
              'সর্বশেষ উত্তরের ডায়াগনস্টিকস (অযাচাইকৃত প্রিভিউ)'
            )
          }}
        </p>
      </div>
      <span
        v-if="statusPill"
        class="inline-flex items-center rounded-full border px-2.5 py-0.5 text-xs font-medium"
        :class="statusPill.classes"
      >
        {{ statusPill.label }}
      </span>
    </div>

    <p v-if="!turn" class="py-6 text-center text-xs text-n-slate-11">
      {{
        text(
          'Send a message to inspect model rounds, read-only tool calls, latency, and token usage.',
          'মডেল রাউন্ড, টুল কল, লেটেন্সি ও টোকেন ব্যবহার দেখতে একটি মেসেজ পাঠান।'
        )
      }}
    </p>

    <div v-else class="mt-4 space-y-4">
      <div class="grid grid-cols-3 gap-2">
        <div class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center">
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Rounds', 'রাউন্ড') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{ turn.trace?.rounds ?? 0 }}
          </p>
        </div>
        <div class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center">
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Tools', 'টুল কল') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{ turn.trace?.tool_calls ?? 0 }}
          </p>
        </div>
        <div class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center">
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Latency', 'সময়') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{ turn.trace?.duration_ms != null ? `${(turn.trace.duration_ms / 1000).toFixed(2)}s` : '—' }}
          </p>
        </div>
      </div>

      <dl class="grid grid-cols-[auto_1fr] gap-x-3 gap-y-1.5 text-xs">
        <dt class="text-n-slate-11">{{ text('Provider', 'প্রোভাইডার') }}</dt>
        <dd class="truncate font-medium text-n-slate-12">
          {{ turn.trace?.provider || text('Offline', 'অফলাইন') }}
        </dd>
        <dt class="text-n-slate-11">{{ text('Model', 'মডেল') }}</dt>
        <dd class="truncate font-medium text-n-slate-12">
          {{ turn.trace?.model || '—' }}
        </dd>
        <dt v-if="turn.publication_version != null" class="text-n-slate-11">
          {{ text('Publication', 'প্রকাশনা') }}
        </dt>
        <dd v-if="turn.publication_version != null" class="font-medium text-n-slate-12">
          #{{ turn.publication_version }}
        </dd>
      </dl>

      <div v-if="toolEvents.length" class="space-y-2">
        <h3 class="text-xs font-semibold text-n-slate-12">
          {{ text('Tool sequence', 'টুল ধাপসমূহ') }}
        </h3>
        <ol class="m-0 list-none space-y-1.5 p-0">
          <li
            v-for="(event, index) in toolEvents"
            :key="`${event.round}-${event.tool}-${index}`"
            class="flex items-center justify-between gap-2 rounded-lg border border-n-weak bg-n-alpha-1 px-2.5 py-1.5 text-xs"
          >
            <span class="min-w-0 truncate text-n-slate-12">
              <span class="me-1.5 font-mono text-[11px] text-n-slate-11"
                >R{{ event.round ?? 0 }}</span
              >
              <span class="font-medium">{{ event.tool }}</span>
            </span>
            <span class="flex shrink-0 items-center gap-2 font-mono text-[11px]">
              <span :class="toolStatusClass(event.status)">{{ event.status }}</span>
              <span v-if="event.duration_ms != null" class="text-n-slate-11"
                >{{ event.duration_ms }}ms</span
              >
            </span>
          </li>
        </ol>
      </div>
    </div>
  </aside>
</template>
