<script setup>
import { computed } from 'vue';

const props = defineProps({
  kind: {
    type: String,
    required: true,
    validator: value => ['stock', 'visibility'].includes(value),
  },
  stock: {
    type: [Number, String, null],
    default: null,
  },
  status: {
    type: String,
    default: '',
  },
  lowStockThreshold: {
    type: Number,
    default: 3,
  },
  locale: {
    type: String,
    default: 'en',
  },
});

const text = (en, bn) => (props.locale === 'bn' ? bn : en);

const badge = computed(() => {
  if (props.kind === 'visibility') {
    if (props.status === 'visible') {
      return {
        label: text('Visible', 'দৃশ্যমান'),
        classes: 'border-emerald-200 bg-emerald-50 text-emerald-800 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300',
        dot: 'bg-emerald-500',
        state: 'visible',
      };
    }
    return {
      label: text('Hidden', 'লুকানো'),
      classes: 'border-slate-200 bg-slate-100 text-slate-700 dark:border-slate-700 dark:bg-slate-800/70 dark:text-slate-300',
      dot: 'bg-slate-400',
      state: 'hidden',
    };
  }

  const raw = props.stock;
  if (raw === null || raw === undefined || raw === '') {
    return {
      label: text('Stock unknown', 'মজুত অজানা'),
      classes: 'border-slate-200 bg-slate-100 text-slate-700 dark:border-slate-700 dark:bg-slate-800/70 dark:text-slate-300',
      dot: 'bg-slate-400',
      state: 'unknown',
    };
  }
  const count = Number(raw);
  if (!Number.isFinite(count) || count < 0) {
    return {
      label: text('Stock unknown', 'মজুত অজানা'),
      classes: 'border-slate-200 bg-slate-100 text-slate-700 dark:border-slate-700 dark:bg-slate-800/70 dark:text-slate-300',
      dot: 'bg-slate-400',
      state: 'unknown',
    };
  }
  if (count === 0) {
    return {
      label: text('Out of stock', 'মজুত নেই'),
      classes: 'border-rose-200 bg-rose-50 text-rose-800 dark:border-rose-900/50 dark:bg-rose-950/50 dark:text-rose-300',
      dot: 'bg-rose-500',
      state: 'out_of_stock',
    };
  }
  if (count <= props.lowStockThreshold) {
    return {
      label: text(`Low stock · ${count}`, `কম মজুত · ${count}`),
      classes: 'border-amber-200 bg-amber-50 text-amber-800 dark:border-amber-900/50 dark:bg-amber-950/50 dark:text-amber-300',
      dot: 'bg-amber-500',
      state: 'low_stock',
    };
  }
  return {
    label: text(`In stock · ${count}`, `মজুত আছে · ${count}`),
    classes: 'border-emerald-200 bg-emerald-50 text-emerald-800 dark:border-emerald-900/50 dark:bg-emerald-950/50 dark:text-emerald-300',
    dot: 'bg-emerald-500',
    state: 'in_stock',
  };
});
</script>

<template>
  <span
    :data-state="badge.state"
    class="inline-flex items-center gap-1.5 whitespace-nowrap rounded-full border px-2.5 py-0.5 text-xs font-medium leading-5"
    :class="badge.classes"
  >
    <span class="size-1.5 rounded-full" :class="badge.dot" aria-hidden="true" />
    {{ badge.label }}
  </span>
</template>
