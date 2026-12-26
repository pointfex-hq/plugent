<script setup>
import { computed } from 'vue';

const props = defineProps({
  turn: {
    type: Object,
    default: null,
  },
  turnIndex: {
    type: Number,
    default: 0,
  },
  totalTurns: {
    type: Number,
    default: 0,
  },
  locale: {
    type: String,
    default: 'en',
  },
});

const emit = defineEmits(['select-turn', 'ask-next']);

const text = (en, bn) => (props.locale === 'bn' ? bn : en);

const toolEvents = computed(() => {
  const events = props.turn?.trace?.events;
  if (!Array.isArray(events)) return [];
  return events.filter(event => event?.type === 'tool_call');
});

const hasPrev = computed(() => props.totalTurns > 1 && props.turnIndex > 0);
const hasNext = computed(
  () => props.totalTurns > 1 && props.turnIndex < props.totalTurns - 1
);

const tokenStats = computed(() => {
  const tr = props.turn?.trace;
  if (!tr) return null;
  const usage = tr.usage || {};
  const inputRaw = usage.input_tokens ?? tr.input_tokens;
  const outputRaw = usage.output_tokens ?? tr.output_tokens;
  const cachedRaw = usage.cached_input_tokens ?? tr.cached_input_tokens;
  const input = Number.isFinite(inputRaw) ? inputRaw : null;
  const output = Number.isFinite(outputRaw) ? outputRaw : null;
  const cached = Number.isFinite(cachedRaw) ? cachedRaw : null;
  if (input === null && output === null && cached === null) return null;
  return { input, output, cached };
});

const statusPill = computed(() => {
  if (!props.turn) return null;
  if (props.turn.outcome === 'safe_fallback') {
    return {
      label: text('Safe fallback', 'নিরাপদ বিকল্প উত্তর'),
      classes:
        'border-amber-200 bg-amber-50 text-amber-800 dark:border-amber-900/50 dark:bg-amber-950/50 dark:text-amber-300',
    };
  }
  return {
    label: text('Read-only · Agentic', 'শুধু-পঠনযোগ্য · এজেন্টিক'),
    classes:
      'border-emerald-200 bg-emerald-50 text-emerald-800 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300',
  };
});

function toolStatusClass(status) {
  if (status === 'ok') return 'text-emerald-700 dark:text-emerald-400';
  if (status === 'rejected' || status === 'error')
    return 'text-rose-700 dark:text-rose-400';
  return 'text-n-slate-11';
}

function formatLineSummary(line) {
  if (!line || typeof line !== 'object') return '';
  const item = line.item_id ?? '–';
  const variant = line.variant_id ?? '–';
  const qty = line.quantity ?? '–';
  return `Item #${item} · Variant #${variant} · Qty ${qty}`;
}
</script>

<template>
  <aside
    data-testid="live-trace-panel"
    class="flex flex-col rounded-2xl border border-n-weak bg-n-solid-1 p-4 shadow-sm sm:p-5"
  >
    <div
      class="flex flex-wrap items-start justify-between gap-2 border-b border-n-weak pb-3"
    >
      <div class="min-w-0">
        <div class="flex items-center gap-1.5">
          <h2 class="text-sm font-semibold text-n-slate-12">
            {{ text('Live engine trace', 'লাইভ ইঞ্জিন ট্রেস') }}
          </h2>
          <span
            class="cursor-help text-xs text-n-slate-10"
            :title="
              text(
                'Preview only — AI wording is generated from read-only published shop tools and cannot place orders or modify records.',
                'শুধু প্রিভিউ — উত্তরটি প্রকাশিত শপ টুল থেকে তৈরি এবং এটি অর্ডার করতে বা রেকর্ড বদলাতে পারে না।'
              )
            "
            aria-label="Preview info"
            >ⓘ</span
          >
        </div>
        <p class="text-xs text-n-slate-11">
          {{
            text(
              'Read-only preview diagnostics',
              'শুধু-পঠনযোগ্য প্রিভিউ ডায়াগনস্টিকস'
            )
          }}
        </p>
      </div>
      <span
        v-if="statusPill"
        class="inline-flex shrink-0 items-center rounded-full border px-2.5 py-0.5 text-xs font-medium"
        :class="statusPill.classes"
      >
        {{ statusPill.label }}
      </span>
    </div>

    <div
      v-if="totalTurns > 0"
      data-testid="turn-switcher"
      class="mt-3 flex flex-col gap-2 border-b border-n-weak pb-3"
    >
      <div class="flex items-center justify-between gap-2">
        <button
          type="button"
          data-testid="trace-prev-turn"
          class="inline-flex h-7 items-center rounded-md border border-n-weak px-2 text-xs font-medium text-n-slate-11 transition-colors duration-150 hover:border-n-brand hover:text-n-brand disabled:cursor-not-allowed disabled:opacity-40"
          :disabled="!hasPrev"
          @click="emit('select-turn', turnIndex - 1)"
        >
          ←
        </button>
        <span class="text-xs font-medium text-n-slate-12">
          {{
            text(
              `Turn ${turnIndex + 1} / ${totalTurns}`,
              `টার্ন ${turnIndex + 1} / ${totalTurns}`
            )
          }}
        </span>
        <button
          type="button"
          data-testid="trace-next-turn"
          class="inline-flex h-7 items-center rounded-md border border-n-weak px-2 text-xs font-medium text-n-slate-11 transition-colors duration-150 hover:border-n-brand hover:text-n-brand disabled:cursor-not-allowed disabled:opacity-40"
          :disabled="!hasNext"
          @click="emit('select-turn', turnIndex + 1)"
        >
          →
        </button>
      </div>
      <div v-if="totalTurns > 1" class="flex flex-wrap gap-1.5">
        <button
          v-for="idx in totalTurns"
          :key="idx"
          type="button"
          :data-testid="`trace-turn-pill-${idx}`"
          class="inline-flex h-6 min-w-6 items-center justify-center rounded-full border px-1.5 text-[11px] font-medium transition-colors duration-150"
          :class="
            idx - 1 === turnIndex
              ? 'border-n-brand bg-n-brand/10 text-n-brand'
              : 'border-n-weak bg-n-alpha-1 text-n-slate-11 hover:border-n-slate-7 hover:text-n-slate-12'
          "
          :aria-current="idx - 1 === turnIndex ? 'true' : undefined"
          @click="emit('select-turn', idx - 1)"
        >
          {{ idx }}
        </button>
      </div>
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
        <div
          class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center"
        >
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Rounds', 'রাউন্ড') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{ turn.trace?.rounds ?? 0 }}
          </p>
        </div>
        <div
          class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center"
        >
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Tools', 'টুল কল') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{ turn.trace?.tool_calls ?? 0 }}
          </p>
        </div>
        <div
          class="rounded-xl border border-n-weak bg-n-alpha-1 p-2.5 text-center"
        >
          <p class="text-[11px] font-medium text-n-slate-11">
            {{ text('Latency', 'সময়') }}
          </p>
          <p class="mt-0.5 text-lg font-semibold text-n-slate-12">
            {{
              turn.trace?.duration_ms != null
                ? `${(turn.trace.duration_ms / 1000).toFixed(2)}s`
                : '—'
            }}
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
        <dd
          v-if="turn.publication_version != null"
          class="font-medium text-n-slate-12"
        >
          #{{ turn.publication_version }}
        </dd>
        <dt v-if="tokenStats" class="text-n-slate-11">
          {{ text('Tokens', 'টোকেন') }}
        </dt>
        <dd
          v-if="tokenStats"
          data-testid="trace-tokens-row"
          class="font-mono text-[11px] font-medium text-n-slate-12"
        >
          {{ tokenStats.input ?? '–' }} in · {{ tokenStats.output ?? '–' }} out ·
          {{ tokenStats.cached ?? 0 }} cached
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
            class="space-y-1 rounded-lg border border-n-weak bg-n-alpha-1 px-2.5 py-1.5 text-xs"
          >
            <div class="flex items-center justify-between gap-2">
              <span class="min-w-0 truncate text-n-slate-12">
                <span class="me-1.5 font-mono text-[11px] text-n-slate-11"
                  >R{{ event.round ?? 0 }}</span
                >
                <span class="font-medium">{{ event.tool }}</span>
              </span>
              <span
                class="flex shrink-0 items-center gap-2 font-mono text-[11px]"
              >
                <span :class="toolStatusClass(event.status)">{{
                  event.status
                }}</span>
                <span v-if="event.duration_ms != null" class="text-n-slate-11"
                  >{{ event.duration_ms }}ms</span
                >
              </span>
            </div>
            <p
              v-if="event.resolved_lines?.length"
              class="m-0 text-[11px] text-n-slate-11"
            >
              {{
                event.resolved_lines.map(formatLineSummary).join(' · ')
              }}
            </p>
            <p
              v-else-if="event.all_returned || event.resolved_item_id"
              class="m-0 flex flex-wrap gap-x-1.5 text-[11px] text-n-slate-11"
            >
              <span v-if="event.resolved_item_id"
                >Item #{{ event.resolved_item_id }}</span
              >
              <span v-if="event.resolved_item_id && event.all_returned">·</span>
              <span v-if="event.all_returned">{{
                text('All results returned', 'সব ফলাফল দেখানো হয়েছে')
              }}</span>
            </p>
          </li>
        </ol>
      </div>
    </div>

    <div class="mt-4 border-t border-n-weak pt-3">
      <button
        type="button"
        data-testid="trace-ask-next"
        class="inline-flex min-h-9 w-full items-center justify-center rounded-lg border border-n-weak bg-n-alpha-1 px-3 text-xs font-medium text-n-slate-12 transition-colors duration-150 hover:border-n-brand hover:text-n-brand focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        @click="emit('ask-next')"
      >
        {{ text('Ask next ↓', 'পরবর্তী প্রশ্ন ↓') }}
      </button>
    </div>
  </aside>
</template>
