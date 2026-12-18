<script setup>
import { computed, ref, watch } from 'vue';
import { getWorkspace } from './workspaceApi';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';

const props = defineProps({
  entry: { type: Object, required: true },
  accountId: { type: [Number, String], required: true },
  fields: { type: Array, default: () => [] },
  timezone: { type: String, default: 'Asia/Dhaka' },
});
const emit = defineEmits(['patch']);
const { t } = usePlugentLocale();
const variants = ref([]);
const topics = computed(() =>
  props.fields.filter(
    field =>
      field.definition.kind === 'topic' && field.publication === 'published'
  )
);
watch(
  () => [props.accountId, props.entry.catalogue_item_id],
  async ([shop, id], _, cleanup) => {
    let active = true;
    cleanup(() => {
      active = false;
    });
    variants.value = [];
    if (!id) return;
    try {
      const { data } = await getWorkspace(shop, 'catalogue/' + id);
      if (active) variants.value = data.data.variants || [];
    } catch {
      // Keep a stale selection visible until the owner explicitly changes it.
    }
  },
  { immediate: true }
);
function select(key, list, id) {
  const row = list.find(item => item.id === Number(id));
  emit('patch', {
    [key + '_id']: row?.id ?? null,
    [key + '_revision']: row?.revision ?? null,
  });
}
</script>

<template>
  <fieldset class="grid gap-2 text-sm">
    <p v-if="entry.lost_variant && !entry.variant_id" role="alert">
      {{ t('PLUGENT_SETUP.staleScope') }}
    </p>
    <legend>{{ t('PLUGENT_SETUP.scopeWindow') }} · {{ timezone }}</legend>
    <label
      >{{ t('PLUGENT_SETUP.startsAt') }}
      <input
        type="datetime-local"
        :class="workspaceFieldClass"
        :value="entry.starts_at"
        @input="emit('patch', { starts_at: $event.target.value })"
      />
    </label>
    <label
      v-for="key in ['conditions', 'exceptions']"
      class="grid gap-1 text-sm font-medium"
      :key="key"
    >
      {{ t('PLUGENT_SETUP.' + key) }}
      <input
        maxlength="1000"
        :class="workspaceFieldClass"
        :value="entry[key]"
        @input="emit('patch', { [key]: $event.target.value })"
      />
    </label>
    <label
      v-for="(list, key) in { topic: topics, variant: variants }"
      :key="key"
    >
      {{ t('PLUGENT_SETUP.' + key + 'Scope') }}
      <select
        :class="workspaceFieldClass"
        :value="entry[key + '_id'] || ''"
        @change="select(key, list, $event.target.value)"
      >
        <option value="">—</option>
        <option v-for="choice in list" :key="choice.id" :value="choice.id">
          {{
            choice.definition?.label ||
            Object.values(choice.options).join(' / ')
          }}
          · #{{ choice.id }}
        </option>
      </select>
      <span
        v-if="
          entry[key + '_id'] &&
          !list.some(
            choice =>
              choice.id === entry[key + '_id'] &&
              choice.revision === entry[key + '_revision']
          )
        "
        role="alert"
        >{{ t('PLUGENT_SETUP.staleScope') }}</span
      >
    </label>
  </fieldset>
</template>
