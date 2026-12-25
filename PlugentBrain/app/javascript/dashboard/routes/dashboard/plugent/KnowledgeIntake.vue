<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import KnowledgeScope from './KnowledgeScope.vue';
import {
  createWorkspaceRecord,
  deleteWorkspaceRecord,
  getWorkspace,
} from './workspaceApi';
import Button from 'dashboard/components-next/button/Button.vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';
import {
  catalogueConflict,
  highlightKnowledge,
  knowledgeKinds,
  knowledgeFields,
  proposeKnowledge,
  reviewFlags,
} from './knowledgeIntake';

const props = defineProps({
  accountId: { type: [Number, String], required: true },
  working: Boolean,
  fields: { type: Array, default: () => [] },
  timezone: { type: String, default: 'Asia/Dhaka' },
});
const emit = defineEmits(['publish']);
const { t, tm } = usePlugentLocale();
const pasted = ref('');
const proposals = ref([]);
const catalogue = ref({});
const suggesting = ref(false);
const usedManualFallback = ref(false);
const suggestionError = ref('');
const gaps = ref([]);
const gapError = ref('');
const decisions = {
  publish: 'PLUGENT_SETUP.reviewPublish',
  private: 'PLUGENT_SETUP.reviewSavePrivate',
  inactive: 'PLUGENT_SETUP.reviewSaveInactive',
};
let generation = 0;

function resetReview() {
  generation += 1;
  pasted.value = '';
  gaps.value = [];
  gapError.value = '';
  proposals.value = [];
  catalogue.value = {};
  suggesting.value = false;
  usedManualFallback.value = false;
  suggestionError.value = '';
}

watch(() => props.accountId, resetReview, { flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
});

function gapLabel(topic) {
  return {
    warranty: t('PLUGENT_SETUP.gapTopics.warranty'),
    allergens: t('PLUGENT_SETUP.gapTopics.allergens'),
    delivery_eta: t('PLUGENT_SETUP.gapTopics.delivery_eta'),
    return_policy: t('PLUGENT_SETUP.gapTopics.return_policy'),
  }[topic];
}

const openGaps = computed(() => gaps.value.filter(gap => !gap.dismissed_at));
const dismissedGaps = computed(() =>
  gaps.value.filter(gap => gap.dismissed_at)
);

async function loadGaps() {
  const account = props.accountId;
  gapError.value = '';
  try {
    const { data } = await getWorkspace(account, 'knowledge/gaps', {
      params: { include_dismissed: true },
    });
    if (props.accountId === account) gaps.value = data.data;
  } catch {
    if (props.accountId === account)
      gapError.value = t('PLUGENT_SETUP.requestFailed');
  }
}

async function dismissGap(id) {
  const account = props.accountId;
  try {
    await deleteWorkspaceRecord(account, `knowledge/gaps/${id}`);
    if (props.accountId === account) {
      const dismissedAt = new Date().toISOString();
      gaps.value = gaps.value.map(gap =>
        gap.id === id ? { ...gap, dismissed_at: dismissedAt } : gap
      );
    }
  } catch {
    if (props.accountId === account)
      gapError.value = t('PLUGENT_SETUP.requestFailed');
  }
}

async function reopenGap(id) {
  const account = props.accountId;
  try {
    const { data } = await createWorkspaceRecord(
      account,
      `knowledge/gaps/${id}/reopen`,
      {}
    );
    if (props.accountId === account) {
      gaps.value = gaps.value.map(gap => (gap.id === id ? data.data : gap));
    }
  } catch {
    if (props.accountId === account)
      gapError.value = t('PLUGENT_SETUP.requestFailed');
  }
}

async function checkCatalogue(id) {
  if (!id) return;
  const request = generation;
  try {
    const { data } = await getWorkspace(props.accountId, `catalogue/${id}`);
    if (request === generation) catalogue.value[id] = data.data;
  } catch {
    if (request === generation) catalogue.value[id] = null;
  }
}

function populate(rows) {
  catalogue.value = {};
  proposals.value = rows.map((row, index) => ({
    ...row,
    index,
    kind: row.kind || 'other',
    aliases: (row.aliases || []).join(', '),
    decision: '',
    reviewed: false,
  }));
  proposals.value.forEach(row => checkCatalogue(row.catalogue_item_id));
}

async function suggest(manual = false) {
  const source = pasted.value;
  if (props.working || suggesting.value || !source.trim()) return;

  generation += 1;
  const request = generation;
  const current = () => request === generation && source === pasted.value;
  suggesting.value = true;
  usedManualFallback.value = false;
  suggestionError.value = '';
  try {
    const { data } = await createWorkspaceRecord(
      props.accountId,
      'knowledge/suggestions',
      manual ? { body: source, manual: true } : { body: source }
    );
    if (!current()) return;
    usedManualFallback.value = data.meta.manual_fallback;
    populate(data.data);
  } catch (error) {
    if (!current()) return;
    const status = error.response?.status;
    if (status >= 400 && status < 500) {
      suggestionError.value =
        tm('PLUGENT_CATALOGUE.errors')[error.response?.data?.error?.code] ||
        t('PLUGENT_SETUP.requestFailed');
      return;
    }
    populate(proposeKnowledge(source));
    usedManualFallback.value = true;
  } finally {
    if (request === generation) suggesting.value = false;
  }
}

const remove = index => {
  proposals.value = proposals.value.filter(row => row.index !== index);
};

function split(row) {
  const parts = row.body
    .split(/\r?\n/)
    .map(line => line.trim())
    .filter(Boolean);
  if (parts.length < 2) return;
  const index = Math.max(...proposals.value.map(item => item.index));
  proposals.value.splice(
    proposals.value.indexOf(row),
    1,
    ...parts.map((body, offset) => ({
      ...row,
      body,
      index: index + offset + 1,
      confirm_ongoing: false,
      title: body.slice(0, 200),
      reviewed: false,
      decision: '',
    }))
  );
}

function combine(row) {
  const next = proposals.value[proposals.value.indexOf(row) + 1];
  if (!next) return;
  row.original += '\n' + next.original;
  row.body += '\n' + next.body;
  row.private_entry ||= next.private_entry;
  row.timed_offer ||= next.timed_offer;
  row.review_flags = [
    ...new Set([
      ...(row.review_flags || []),
      ...(next.review_flags || []),
      'ambiguous_product',
    ]),
  ];
  row.reviewed = false;
  row.confirm_ongoing = false;
  row.decision = '';
  remove(next.index);
}

const draftFlags = row => reviewFlags(`${row.title}\n${row.body}`);

function requiresReview(row) {
  if (row.review_flags?.length) return true;
  const flags = draftFlags(row);
  return (
    flags.catalogueClaim ||
    (row.decision === 'publish' && (row.private_entry || flags.likelyPrivate))
  );
}

const canSave = row =>
  !props.working &&
  !suggesting.value &&
  row.decision &&
  (row.decision !== 'publish' || row.expires_at || row.confirm_ongoing) &&
  (!requiresReview(row) || row.reviewed);

function publicationEffect(row) {
  if (row.decision === 'private')
    return t('PLUGENT_SETUP.knowledgeSavedPrivate');
  if (row.decision === 'inactive')
    return t('PLUGENT_SETUP.knowledgeSavedInactive');
  try {
    const fields = knowledgeFields(row, props.timezone);
    if (fields.expires_at && Date.parse(fields.expires_at) <= Date.now())
      return t('PLUGENT_SETUP.knowledgeExpired');
    if (fields.starts_at && Date.parse(fields.starts_at) > Date.now())
      return t('PLUGENT_SETUP.startsAt') + ' ' + row.starts_at;
  } catch {
    return t('PLUGENT_SETUP.verifyDraftDate');
  }
  return t('PLUGENT_SETUP.reviewPublishEffect');
}

function saveReviewed(row) {
  if (!canSave(row)) return;
  const request = generation;
  const {
    kind,
    title,
    body,
    expires_at,
    timed_offer,
    category,
    catalogue_item_id,
    aliases,
  } = row;
  const entry = {
    confirm_ongoing: row.confirm_ongoing === true && !row.expires_at,
    starts_at: row.starts_at,
    conditions: row.conditions,
    exceptions: row.exceptions,
    variant_id: row.variant_id,
    variant_revision: row.variant_revision,
    topic_id: row.topic_id,
    topic_revision: row.topic_revision,
    kind,
    title,
    body,
    expires_at,
    timed_offer,
    category,
    catalogue_item_id,
    aliases,
    review_decision: row.decision,
  };
  emit('publish', entry, () => {
    if (request === generation) remove(row.index);
  });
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
      <p v-if="suggestionError" role="alert">{{ suggestionError }}</p>
      <p v-if="usedManualFallback" role="status">
        {{ t('PLUGENT_SETUP.suggestionFallback') }}
      </p>
    </form>
    <form
      v-for="row in proposals"
      :key="row.index"
      class="grid gap-3 rounded-lg border border-n-weak p-3 md:grid-cols-2"
      @submit.prevent="saveReviewed(row)"
      @input="
        event => {
          if (event.target.name !== 'review-acknowledged') {
            row.reviewed = false;
            if (event.target.name !== 'ongoing') row.confirm_ongoing = false;
          }
        }
      "
    >
      <div class="space-y-2 break-words">
        <h4 class="font-medium">{{ t('PLUGENT_SETUP.originalLine') }}</h4>
        <button type="button" class="text-n-brand" @click="split(row)">
          {{ t('PLUGENT_SETUP.splitLines') }}
        </button>
        <button
          v-if="row !== proposals.at(-1)"
          type="button"
          class="ms-3 text-n-brand"
          @click="combine(row)"
        >
          {{ t('PLUGENT_SETUP.combineNext') }}
        </button>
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
        <KnowledgeScope
          :entry="row"
          :fields="fields"
          :account-id="accountId"
          :timezone="timezone"
          @patch="Object.assign(row, $event, { reviewed: false })"
        />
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
          v-if="row.private_entry || draftFlags(row).likelyPrivate"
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
          v-else-if="draftFlags(row).catalogueClaim"
          class="text-sm text-n-slate-11"
        >
          {{ t('PLUGENT_SETUP.catalogueWarning') }}
        </p>
      </div>
      <div class="grid gap-2">
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_SETUP.entryKind') }}
          <select v-model="row.kind" :class="workspaceFieldClass">
            <option v-for="kind in knowledgeKinds" :key="kind" :value="kind">
              {{ t(`PLUGENT_SETUP.${kind === 'other' ? 'otherEntry' : kind}`) }}
            </option>
          </select>
        </label>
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
            :required="row.timed_offer || draftFlags(row).timedOffer"
          />
        </label>
        <label v-if="row.decision === 'publish' && !row.expires_at">
          <input
            v-model="row.confirm_ongoing"
            type="checkbox"
            name="ongoing"
            required
          />
          {{ t('PLUGENT_SETUP.ongoing') }}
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
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_SETUP.knowledgeAliases') }}
          <input
            v-model="row.aliases"
            :class="workspaceFieldClass"
            maxlength="640"
          />
        </label>
        <label class="grid gap-2 text-sm font-medium text-n-slate-11">
          {{ t('PLUGENT_SETUP.reviewDecision') }}
          <select
            v-model="row.decision"
            :aria-label="t('PLUGENT_SETUP.reviewDecision')"
            :class="workspaceFieldClass"
            required
          >
            <option value="" disabled>
              {{ t('PLUGENT_SETUP.chooseReviewDecision') }}
            </option>
            <option
              v-for="(label, decision) in decisions"
              :key="decision"
              :value="decision"
            >
              {{ t(label) }}
            </option>
          </select>
        </label>
        <p v-if="row.decision" class="text-sm text-n-slate-11">
          {{ publicationEffect(row) }}
        </p>
        <label
          v-if="requiresReview(row)"
          class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
        >
          <input
            v-model="row.reviewed"
            name="review-acknowledged"
            type="checkbox"
            class="h-4 w-4 shrink-0 accent-n-brand"
            required
          />
          {{ t('PLUGENT_SETUP.confirmDraftReview') }}
        </label>
        <div class="flex flex-wrap gap-2">
          <Button
            type="submit"
            :disabled="!canSave(row)"
            :label="t(decisions[row.decision] || 'PLUGENT_SETUP.saveEntry')"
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
  <section class="space-y-2">
    <Button
      type="button"
      variant="outline"
      :label="t('PLUGENT_SETUP.knowledgeGaps')"
      @click="loadGaps"
    />
    <p v-if="gapError" role="alert">{{ gapError }}</p>
    <ul v-if="openGaps.length">
      <li
        v-for="gap in openGaps"
        :key="gap.id"
        class="flex items-center justify-between gap-2"
      >
        <span>{{ gapLabel(gap.topic) }}</span>
        <Button
          type="button"
          variant="ghost"
          :label="t('PLUGENT_SETUP.dismissGap')"
          @click="dismissGap(gap.id)"
        />
      </li>
    </ul>
    <div v-if="dismissedGaps.length" class="space-y-1">
      <p class="text-xs font-medium text-n-slate-11">
        {{ t('PLUGENT_SETUP.dismissedGaps') }}
      </p>
      <ul>
        <li
          v-for="gap in dismissedGaps"
          :key="gap.id"
          class="flex items-center justify-between gap-2"
        >
          <span>{{ gapLabel(gap.topic) }}</span>
          <Button
            type="button"
            variant="ghost"
            :label="t('PLUGENT_SETUP.reopenGap')"
            @click="reopenGap(gap.id)"
          />
        </li>
      </ul>
    </div>
  </section>
</template>
