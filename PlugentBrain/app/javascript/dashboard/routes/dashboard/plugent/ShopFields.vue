<script setup>
import { ref, watch } from 'vue';
import {
  getWorkspace,
  createWorkspaceRecord,
  updateWorkspace,
} from './workspaceApi';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';

const props = defineProps({
  accountId: { type: [Number, String], required: true },
});
const emit = defineEmits(['updated', 'created']);
const { t } = usePlugentLocale();
const fields = ref([]);
const working = ref(false);
const failed = ref(false);
const editing = ref(null);
const empty = () => ({
  label: '',
  meaning: '',
  type: 'text',
  kind: 'attribute',
  unit: '',
  aliases: '',
  choices: '',
});
const draft = ref(empty());
const types = ['text', 'choice', 'integer', 'decimal', 'boolean'];
const kinds = ['attribute', 'axis', 'topic'];
let generation = 0;

function reset(field = null) {
  editing.value = field;
  const data = field?.definition || {};
  draft.value = {
    ...empty(),
    ...data,
    aliases: (data.aliases || []).join(', '),
    choices: (data.choices || []).join(', '),
  };
}

async function request(operation, list = false) {
  generation += 1;
  const token = generation;
  const shop = props.accountId;
  working.value = true;
  failed.value = false;
  try {
    const {
      data: { data },
    } = await operation(shop);
    if (token !== generation || shop !== props.accountId) return;
    fields.value = list
      ? data
      : [...fields.value.filter(row => row.id !== data.id), data];
    const created = !list && !fields.value.some(row => row.id === data.id);
    emit('updated', fields.value);
    if (created) emit('created', data);
    if (!list) reset();
  } catch {
    if (token === generation) failed.value = true;
  } finally {
    if (token === generation) working.value = false;
  }
}

function startAttribute(label) {
  reset();
  draft.value.label = label;
  draft.value.meaning = label;
}
defineExpose({ startAttribute });

function load() {
  fields.value = [];
  reset();
  return request(shop => getWorkspace(shop, 'shop_fields'), true);
}
watch(() => props.accountId, load, { immediate: true });

const tokens = value =>
  value
    .split(',')
    .map(s => s.trim())
    .filter(Boolean);
function save() {
  const definition = {
    ...draft.value,
    aliases: tokens(draft.value.aliases),
    choices: draft.value.type === 'choice' ? tokens(draft.value.choices) : [],
  };
  if (!definition.unit) delete definition.unit;
  const row = editing.value;
  return request(shop =>
    row
      ? updateWorkspace(shop, 'shop_fields/' + row.id, {
          definition,
          revision: row.revision,
        })
      : createWorkspaceRecord(shop, 'shop_fields', { definition })
  );
}

function change(row, publication) {
  return request(shop =>
    updateWorkspace(shop, 'shop_fields/' + row.id, {
      revision: row.revision,
      publication,
    })
  );
}
</script>

<template>
  <section class="space-y-3 border-t border-n-weak pt-4">
    <h3 class="font-semibold">{{ t('PLUGENT_SETUP.shopFields') }}</h3>
    <div v-if="failed" role="alert">
      {{ t('PLUGENT_SETUP.requestFailed') }}
      <button type="button" class="underline" @click="load">
        {{ t('PLUGENT_SETUP.reload') }}
      </button>
    </div>
    <form class="grid gap-3 sm:grid-cols-2" @submit.prevent="save">
      <label v-for="key in ['label', 'meaning', 'aliases', 'unit']" :key="key">
        {{ t('PLUGENT_SETUP.field_' + key) }}
        <input
          v-model.trim="draft[key]"
          :name="key"
          :class="workspaceFieldClass"
          :required="['label', 'meaning'].includes(key)"
          maxlength="160"
        />
      </label>
      <label v-for="key in ['kind', 'type']" :key="key">
        {{ t('PLUGENT_SETUP.field_' + key) }}
        <select v-model="draft[key]" :name="key" :class="workspaceFieldClass">
          <option
            v-for="option in key === 'kind' ? kinds : types"
            :key="option"
            :value="option"
          >
            {{ t('PLUGENT_SETUP.field_' + option) }}
          </option>
        </select>
      </label>
      <label v-if="draft.type === 'choice'">
        {{ t('PLUGENT_SETUP.field_choices') }}
        <input v-model="draft.choices" required :class="workspaceFieldClass" />
      </label>
      <div class="flex gap-3 sm:col-span-2">
        <button
          type="submit"
          class="min-h-11 rounded-lg bg-n-brand px-4 text-white"
          :disabled="working || failed"
        >
          {{ t('PLUGENT_SETUP.saveDraft') }}
        </button>
        <button v-if="editing" type="button" @click="reset()">
          {{ t('PLUGENT_SETUP.cancelEdit') }}
        </button>
      </div>
    </form>
    <article
      v-for="row in fields"
      :key="row.id"
      class="border-t border-n-weak py-3"
    >
      <strong>{{ row.definition.label }}</strong> {{ row.definition.unit }}
      <p>{{ row.definition.meaning }}</p>
      <p>{{ t('PLUGENT_SETUP.' + row.publication) }}</p>
      <fieldset
        v-if="row.publication !== 'retired'"
        :disabled="working || failed || !!editing"
        class="flex flex-wrap gap-4 text-n-brand"
      >
        <button type="button" @click="reset(row)">
          {{ t('PLUGENT_SETUP.editField') }}
        </button>
        <button
          v-if="row.publication !== 'published'"
          type="button"
          data-action="publish"
          @click="change(row, 'published')"
        >
          {{ t('PLUGENT_SETUP.publishField') }}
        </button>
        <button v-else type="button" @click="change(row, 'private')">
          {{ t('PLUGENT_SETUP.withdrawField') }}
        </button>
        <button type="button" @click="change(row, 'retired')">
          {{ t('PLUGENT_SETUP.archiveField') }}
        </button>
      </fieldset>
    </article>
  </section>
</template>
