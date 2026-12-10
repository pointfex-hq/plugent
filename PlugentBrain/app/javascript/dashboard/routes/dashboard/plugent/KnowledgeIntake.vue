<script setup>
import { ref } from 'vue';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';
import Button from 'dashboard/components-next/button/Button.vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';
import {
  catalogueConflict,
  highlightKnowledge,
  proposeKnowledge,
  reviewFlags,
} from './knowledgeIntake';

const props = defineProps({
  accountId: { type: [Number, String], required: true },
  working: Boolean,
});
const emit = defineEmits(['publish']);
const { t } = usePlugentLocale();
const pasted = ref('');
const proposals = ref([]);
const catalogue = ref({});
const suggesting = ref(false);
const usedManualFallback = ref(false);
async function checkCatalogue(id) {
  if (!id) return;
  try {
    const { data } = await getWorkspace(props.accountId, `catalogue/${id}`);
    catalogue.value[id] = data.data;
  } catch {
    catalogue.value[id] = null;
  }
}
async function suggest(manual = false) {
  const source = pasted.value;
  suggesting.value = true;
  usedManualFallback.value = false;
  try {
    const { data } = await createWorkspaceRecord(
      props.accountId,
      'knowledge/suggestions',
      manual ? { body: source, manual: true } : { body: source }
    );
    if (source !== pasted.value) return;
    usedManualFallback.value = data.meta.manual_fallback;
    proposals.value = data.data.map((row, index) => ({
      ...row,
      index,
      reviewed: false,
    }));
    proposals.value.forEach(row => checkCatalogue(row.catalogue_item_id));
  } catch {
    if (source !== pasted.value) return;
    proposals.value = proposeKnowledge(source);
    usedManualFallback.value = true;
  } finally {
    suggesting.value = false;
  }
}
const remove = index => {
  proposals.value = proposals.value.filter(row => row.index !== index);
};

function publish(row) {
  const {
    index,
    original,
    review_flags: flags,
    scope_hint: scope,
    reviewed,
    ...entry
  } = row;
  if (flags?.length && !reviewed) return;
  emit('publish', { kind: 'other', ...entry, active: true }, () =>
    remove(index)
  );
}
</script>

<template>
  <section class="grid gap-3" aria-labelledby="plugent-knowledge-intake">
    <h3 id="plugent-knowledge-intake" class="font-semibold">
      {{ t('PLUGENT_SETUP.intake') }}
    </h3>
    <form class="grid gap-2" @submit.prevent="suggest(true)">
      <label class="grid gap-2 text-sm font-medium text-n-slate-11">
        {{ t('PLUGENT_SETUP.pasteOrDictate') }}
        <textarea
          v-model="pasted"
          :class="workspaceFieldClass"
          rows="4"
          maxlength="8000"
          required
        />
      </label>
      <Button
        type="submit"
        :disabled="working || suggesting || !pasted.trim()"
        :label="t('PLUGENT_SETUP.reviewProposals')"
      />
      <Button
        type="button"
        :disabled="working || suggesting || !pasted.trim()"
        :label="t('PLUGENT_SETUP.suggestDrafts')"
        @click="suggest()"
      />
      <p v-if="usedManualFallback" role="status">
        {{ t('PLUGENT_SETUP.suggestionFallback') }}
      </p>
    </form>
    <form
      v-for="row in proposals"
      :key="row.index"
      class="grid gap-3 rounded-lg border border-n-weak p-3 md:grid-cols-2"
      @submit.prevent="publish(row)"
    >
      <div class="space-y-2 break-words">
        <h4 class="font-medium">{{ t('PLUGENT_SETUP.originalLine') }}</h4>
        <p>
          <component
            :is="index % 2 ? 'mark' : 'span'"
            v-for="(part, index) in highlightKnowledge(row.original)"
            :key="index"
            :class="index % 2 ? 'text-lg font-semibold' : undefined"
          >
            {{ part }}
          </component>
        </p>
        <p v-if="row.scope_hint">
          {{ t('PLUGENT_SETUP.suggestedScope', { scope: row.scope_hint }) }}
        </p>
        <ul v-if="row.review_flags?.length" class="list-disc pl-4">
          <li v-if="row.review_flags.includes('ambiguous_product')">
            {{ t('PLUGENT_SETUP.verifyDraftScope') }}
          </li>
          <li v-if="row.review_flags.includes('ambiguous_amount')">
            {{ t('PLUGENT_SETUP.verifyDraftAmount') }}
          </li>
          <li v-if="row.review_flags.includes('ambiguous_date')">
            {{ t('PLUGENT_SETUP.verifyDraftDate') }}
          </li>
        </ul>
        <p
          v-if="row.private_entry || reviewFlags(row.body).likelyPrivate"
          class="text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_SETUP.privateWarning') }}
        </p>
        <p
          v-if="catalogueConflict(row.body, catalogue[row.catalogue_item_id])"
          class="text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_SETUP.catalogueMismatch') }}
        </p>
        <p
          v-else-if="reviewFlags(row.body).catalogueClaim"
          class="text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_SETUP.catalogueWarning') }}
        </p>
      </div>
      <div class="grid gap-2">
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_SETUP.entryTitle') }}
          <input
            v-model="row.title"
            :class="workspaceFieldClass"
            maxlength="200"
            required
          />
        </label>
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_SETUP.entryBody') }}
          <textarea
            v-model="row.body"
            :class="workspaceFieldClass"
            maxlength="8000"
            required
          />
        </label>
        <label class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12">
          <input
            v-model="row.private_entry"
            type="checkbox"
            class="h-4 w-4 shrink-0 accent-n-brand"
          />
          {{ t('PLUGENT_SETUP.privateEntry') }}
        </label>
        <label class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12">
          <input
            v-model="row.timed_offer"
            type="checkbox"
            class="h-4 w-4 shrink-0 accent-n-brand"
          />
          {{ t('PLUGENT_SETUP.timedOffer') }}
        </label>
        <label>
          {{ t('PLUGENT_SETUP.offerEnd') }}
          <input
            v-model="row.expires_at"
            type="datetime-local"
            :required="row.timed_offer"
          />
        </label>
        <label>
          {{ t('PLUGENT_SETUP.knowledgeCategory') }}
          <input
            v-model="row.category"
            maxlength="100"
            :disabled="!!row.catalogue_item_id"
          />
        </label>
        <label>
          {{ t('PLUGENT_SETUP.knowledgeProduct') }}
          <input
            v-model.number="row.catalogue_item_id"
            type="number"
            min="1"
            :disabled="!!row.category"
            @change="checkCatalogue(row.catalogue_item_id)"
          />
        </label>
        <label
          v-if="row.review_flags?.length"
          class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
        >
          <input
            v-model="row.reviewed"
            type="checkbox"
            class="h-4 w-4 shrink-0 accent-n-brand"
            required
          />
          {{ t('PLUGENT_SETUP.confirmDraftReview') }}
        </label>
        <div class="flex flex-wrap gap-2">
          <Button
            type="submit"
            :disabled="
              working || (row.review_flags?.length > 0 && !row.reviewed)
            "
            :label="t('PLUGENT_SETUP.approvePublish')"
          />
          <Button
            type="button"
            variant="ghost"
            :disabled="working"
            :label="t('PLUGENT_SETUP.rejectProposal')"
            @click="remove(row.index)"
          />
        </div>
      </div>
    </form>
  </section>
</template>
