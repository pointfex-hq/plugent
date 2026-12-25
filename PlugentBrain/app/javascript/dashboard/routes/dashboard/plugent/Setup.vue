<script setup>
import { onBeforeUnmount, ref, watch } from 'vue';
import ShopFields from './ShopFields.vue';
import KnowledgeIntake from './KnowledgeIntake.vue';
import {
  knowledgeFields,
  knowledgeKinds,
  shopTime,
  reviewFlags,
} from './knowledgeIntake';
import KnowledgeScope from './KnowledgeScope.vue';
import { usePlugentLocale } from './usePlugentLocale';
import { workspaceFieldClass } from './workspaceStyles';
import Button from 'dashboard/components-next/button/Button.vue';
import { useAccount } from 'dashboard/composables/useAccount';
import {
  createWorkspaceRecord,
  getWorkspace,
  updateWorkspace,
} from './workspaceApi';

const { t, tm } = usePlugentLocale();
const { accountId, accountScopedRoute, route } = useAccount();
const profile = ref(null);
const settings = ref(null);
const shopFields = ref([]);
const savedZone = ref('Asia/Dhaka');
const templates = ref([]);
const entries = ref([]);
const nextKnowledgeCursor = ref(null);
const templateKey = ref('');
const errorMessage = ref('');
const saved = ref(false);
const loading = ref(true);
const working = ref(false);
const emptyEntry = () => ({
  kind: 'faq',
  title: '',
  body: '',
  active: true,
  private_entry: false,
  timed_offer: false,
  expires_at: '',
  category: '',
  catalogue_item_id: null,
  aliases: '',
});
const entry = ref(emptyEntry());
let generation = 0;

const fieldClass = workspaceFieldClass;
const publicationLabels = {
  scheduled: 'PLUGENT_SETUP.scheduled',
  published: 'PLUGENT_SETUP.knowledgePublished',
  private: 'PLUGENT_SETUP.knowledgeSavedPrivate',
  inactive: 'PLUGENT_SETUP.knowledgeSavedInactive',
  expired: 'PLUGENT_SETUP.knowledgeExpired',
};
function publicationLabel(item) {
  if (
    item.publication_status === 'published' &&
    item.assistant_eligible === false
  ) {
    return t('PLUGENT_SETUP.knowledgePublishedUnavailable');
  }

  return t(
    publicationLabels[item.publication_status] ||
      (item.active ? 'PLUGENT_SETUP.active' : 'PLUGENT_SETUP.inactive')
  );
}
const selectedTemplate = key =>
  templates.value.find(template => template.key === key);

function showError(error) {
  errorMessage.value =
    tm('PLUGENT_CATALOGUE.errors')[error.response?.data?.error?.code] ||
    t('PLUGENT_SETUP.requestFailed');
}

function editEntry(item) {
  entry.value = {
    ...item,
    aliases: (item.aliases || []).join(', '),
    starts_at: shopTime(item.starts_at, savedZone.value),
    expires_at: shopTime(item.expires_at, savedZone.value),
  };
}

async function load() {
  const shop = accountId.value;
  generation += 1;
  const request = generation;
  loading.value = true;
  working.value = false;
  saved.value = false;
  errorMessage.value = '';
  profile.value = null;
  settings.value = null;
  shopFields.value = [];
  templates.value = [];
  entries.value = [];
  nextKnowledgeCursor.value = null;
  entry.value = emptyEntry();

  try {
    const [setup, available, preferences, knowledge] = await Promise.all(
      ['setup', 'templates', 'settings', 'knowledge'].map(path =>
        getWorkspace(shop, path)
      )
    );
    if (request !== generation) return;
    profile.value = setup.data.data;
    if (route?.query?.section === 'settings') profile.value.step = 2;
    templates.value = available.data.data;
    templateKey.value = profile.value.template_key || 'blank';
    settings.value = preferences.data.data;
    savedZone.value = settings.value.shop_timezone || 'Asia/Dhaka';
    entries.value = knowledge.data.data;
    nextKnowledgeCursor.value = knowledge.data.meta.next_cursor;
    const knowledgeId = Number(route?.query?.knowledge_id);
    if (Number.isSafeInteger(knowledgeId) && knowledgeId > 0) {
      profile.value.step = 3;
      let target = entries.value.find(item => item.id === knowledgeId);
      if (!target) {
        const { data } = await getWorkspace(shop, 'knowledge', {
          params: { cursor: String(knowledgeId - 1) },
        });
        if (request !== generation) return;
        target = data.data.find(item => item.id === knowledgeId);
        if (target) entries.value = [...entries.value, target];
      }
      if (target) editEntry(target);
    }
  } catch (error) {
    if (request === generation) showError(error);
  } finally {
    if (request === generation) loading.value = false;
  }
}

async function save(action) {
  if (working.value) return;
  const shop = accountId.value;
  const request = generation;
  const isCurrent = () => request === generation;
  working.value = true;
  errorMessage.value = '';
  saved.value = false;
  try {
    await action(shop, isCurrent);
    if (isCurrent()) saved.value = true;
  } catch (error) {
    if (isCurrent()) showError(error);
  } finally {
    if (isCurrent()) working.value = false;
  }
}

const goTo = (step, completed = false) =>
  save(async (shop, isCurrent) => {
    const { data } = await updateWorkspace(shop, 'setup', {
      revision: profile.value.revision,
      template_key: templateKey.value,
      step,
      completed,
    });
    if (!isCurrent()) return;
    profile.value = data.data;
    if (!settings.value.revision) {
      settings.value.tone =
        selectedTemplate(profile.value.template_key)?.tone || 'professional';
    }
  });

const setPreviewModelOverride = event => {
  const value = event.target.value;
  const overrides = { ...settings.value.assistant_channel_overrides.test_chat };
  if (value === 'inherit') delete overrides.model_written_replies;
  else overrides.model_written_replies = value === 'true';
  settings.value.assistant_channel_overrides.test_chat = overrides;
};

const setPreviewPhotoMatching = event => {
  settings.value.assistant_channel_overrides.test_chat = {
    ...settings.value.assistant_channel_overrides.test_chat,
    photo_matching: event.target.checked,
  };
};

const saveSettings = () =>
  save(async (shop, isCurrent) => {
    const {
      delivery_fee_inside_dhaka_bdt: inside,
      delivery_fee_outside_dhaka_bdt: outside,
      ...attributes
    } = settings.value;
    const { data } = await updateWorkspace(shop, 'settings', {
      ...attributes,
      delivery_fee_bdt: attributes.delivery_fee_bdt || null,
      delivery_fee_inside_dhaka_bdt: inside || null,
      delivery_fee_outside_dhaka_bdt: outside || null,
    });
    if (isCurrent()) {
      settings.value = data.data;
      savedZone.value = data.data.shop_timezone;
    }
  });

const persistEntry = (record, onSaved) =>
  save(async (shop, isCurrent) => {
    const { id, ...attributes } = record;
    const fields = knowledgeFields(attributes, savedZone.value);
    const { data } = id
      ? await updateWorkspace(shop, `knowledge/${id}`, fields)
      : await createWorkspaceRecord(shop, 'knowledge', fields);
    if (!isCurrent()) return;
    entries.value = id
      ? entries.value.map(item => (item.id === id ? data.data : item))
      : [...entries.value, data.data];
    onSaved();
  });

const saveEntry = () =>
  persistEntry(entry.value, () => {
    entry.value = emptyEntry();
  });
const loadMore = () =>
  save(async (shop, isCurrent) => {
    const { data } = await getWorkspace(shop, 'knowledge', {
      params: { cursor: nextKnowledgeCursor.value },
    });
    if (!isCurrent()) return;
    const rows = data.data.filter(
      item => !entries.value.some(row => row.id === item.id)
    );
    entries.value = [...entries.value, ...rows];
    nextKnowledgeCursor.value = data.meta.next_cursor;
  });

watch(accountId, load, { immediate: true, flush: 'sync' });
onBeforeUnmount(() => {
  generation += 1;
});
</script>

<template>
  <main
    class="min-w-0 flex-1 overflow-auto bg-n-background px-4 py-6 mb-20 md:mb-0 md:px-10 md:py-9"
  >
    <div class="mx-auto w-full max-w-4xl space-y-7">
      <header>
        <h1 class="text-2xl font-semibold tracking-tight text-n-slate-12">
          {{ t('PLUGENT_SETUP.title') }}
        </h1>
        <p v-if="profile" class="mt-1 text-sm text-n-slate-11">
          {{ t('PLUGENT_SETUP.progress', { step: profile.step }) }}
        </p>
      </header>
      <p v-if="loading" role="status">{{ t('PLUGENT_SETUP.loading') }}</p>
      <div v-if="errorMessage" class="flex flex-wrap items-center gap-3">
        <p role="alert" class="text-sm text-n-ruby-11">{{ errorMessage }}</p>
        <Button
          class="min-h-11"
          type="button"
          variant="ghost"
          :label="t('PLUGENT_SETUP.reload')"
          @click="load"
        />
      </div>
      <p v-if="saved" role="status" class="text-sm text-n-slate-11">
        {{ t('PLUGENT_SETUP.saved') }}
      </p>

      <section
        v-if="profile"
        class="space-y-4 rounded-xl border border-n-weak bg-n-solid-1 p-5 sm:p-6"
      >
        <template v-if="profile.step === 1">
          <h2 class="text-base font-semibold text-n-slate-12">
            {{ t('PLUGENT_SETUP.template') }}
          </h2>
          <RouterLink
            :to="accountScopedRoute('plugent_catalogue_import')"
            class="text-n-brand underline"
          >
            {{ t('PLUGENT_SETUP.startCsv') }}
          </RouterLink>
          <form class="space-y-4" @submit.prevent="goTo(2)">
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.businessType') }}
              <select v-model="templateKey" :class="fieldClass" required>
                <option value="blank">{{ t('PLUGENT_SETUP.blank') }}</option>
                <option value="" disabled>
                  {{ t('PLUGENT_SETUP.selectTemplate') }}
                </option>
                <option
                  v-for="item in templates"
                  :key="item.key"
                  :value="item.key"
                >
                  {{ t(`PLUGENT_SETUP.${item.key}`) }}
                </option>
              </select>
            </label>
            <div v-if="selectedTemplate(templateKey)" class="space-y-1 text-sm">
              <p>
                {{ t('PLUGENT_SETUP.fields') }}
                {{
                  selectedTemplate(templateKey)
                    .fields.map(field => t(`PLUGENT_SETUP.${field}`))
                    .join(', ')
                }}
              </p>
              <p>
                {{ t(`PLUGENT_SETUP.templateWorkflow.${templateKey}`) }}
              </p>
              <p>{{ t(`PLUGENT_SETUP.templateSample.${templateKey}`) }}</p>
            </div>
            <Button
              class="min-h-11"
              type="submit"
              :disabled="working"
              :label="t('PLUGENT_SETUP.continue')"
            />
          </form>
        </template>

        <template v-else-if="profile.step === 2">
          <h2
            id="business-settings"
            class="text-base font-semibold text-n-slate-12"
          >
            {{ t('PLUGENT_SETUP.settings') }}
          </h2>
          <form class="grid gap-4" @submit.prevent="saveSettings">
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.language') }}
              <select v-model="settings.language" :class="fieldClass">
                <option value="en">
                  {{ t('PLUGENT_SETUP.languageEnglish') }}
                </option>
                <option value="bn" lang="bn">
                  {{ t('PLUGENT_SETUP.languageBangla') }}
                </option>
              </select>
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.tone') }}
              <select v-model="settings.tone" :class="fieldClass">
                <option value="friendly">
                  {{ t('PLUGENT_SETUP.friendly') }}
                </option>
                <option value="professional">
                  {{ t('PLUGENT_SETUP.professional') }}
                </option>
              </select>
            </label>
            <label
              >{{ t('PLUGENT_SETUP.shopTimezone')
              }}<input
                v-model="settings.shop_timezone"
                :class="fieldClass"
                required
            /></label>
            <label
              >{{ t('PLUGENT_SETUP.fulfillment') }}
              <select v-model="settings.fulfillment_method" :class="fieldClass">
                <option
                  v-for="method in ['delivery', 'pickup']"
                  :key="method"
                  :value="method"
                >
                  {{ t('PLUGENT_SETUP.' + method) }}
                </option>
              </select>
            </label>
            <label
              >{{ t('PLUGENT_SETUP.deliveryMode') }}
              <select v-model="settings.delivery_mode" :class="fieldClass">
                <option
                  v-for="mode in ['unconfigured', 'flat', 'zoned']"
                  :key="mode"
                  :value="mode"
                >
                  {{ t('PLUGENT_SETUP.' + mode) }}
                </option>
              </select>
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.deliveryFee') }}
              <input
                v-model="settings.delivery_fee_bdt"
                :disabled="settings.delivery_mode !== 'flat'"
                :class="fieldClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.deliveryFeeInsideDhaka') }}
              <input
                v-model="settings.delivery_fee_inside_dhaka_bdt"
                :disabled="settings.delivery_mode !== 'zoned'"
                :class="fieldClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
                aria-describedby="delivery-fee-zones-help"
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.deliveryFeeOutsideDhaka') }}
              <input
                v-model="settings.delivery_fee_outside_dhaka_bdt"
                :disabled="settings.delivery_mode !== 'zoned'"
                :class="fieldClass"
                inputmode="decimal"
                pattern="[0-9]{1,10}([.][0-9]{1,2})?"
                aria-describedby="delivery-fee-zones-help"
              />
            </label>
            <p id="delivery-fee-zones-help" class="text-sm">
              {{ t('PLUGENT_SETUP.deliveryFeeZonesHelp') }}
            </p>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.instructions') }}
              <textarea
                v-model="settings.instructions"
                :class="fieldClass"
                rows="3"
                maxlength="4000"
              />
            </label>
            <label
              class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
              ><input
                v-model="settings.assistant_enabled"
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
              />
              {{ t('PLUGENT_SETUP.shopAssistant') }}</label
            >
            <label>
              <input
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
                disabled
                :checked="false"
                @change="setPreviewPhotoMatching"
              />
              {{ t('PLUGENT_SETUP.previewPhotoMatching') }}
            </label>
            <label
              class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
              ><input
                v-model="settings.model_written_replies"
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
              />
              {{ t('PLUGENT_SETUP.modelReplies') }}</label
            >
            <label>
              {{ t('PLUGENT_SETUP.previewModelOverride') }}
              <select
                :value="
                  settings.assistant_channel_overrides.test_chat
                    ?.model_written_replies ?? 'inherit'
                "
                :class="fieldClass"
                @change="setPreviewModelOverride"
              >
                <option value="inherit">
                  {{ t('PLUGENT_SETUP.inheritShop') }}
                </option>
                <option value="true">
                  {{ t('PLUGENT_SETUP.enablePreviewModel') }}
                </option>
                <option value="false">
                  {{ t('PLUGENT_SETUP.disablePreviewModel') }}
                </option>
              </select>
            </label>
            <Button
              class="min-h-11"
              type="submit"
              :disabled="working"
              :label="t('PLUGENT_SETUP.saveSettings')"
            />
          </form>
          <Button
            class="min-h-11"
            type="button"
            :disabled="working"
            :label="t('PLUGENT_SETUP.continue')"
            @click="goTo(3)"
          />
        </template>

        <template v-else-if="profile.step === 3">
          <h2 class="text-base font-semibold text-n-slate-12">
            {{ t('PLUGENT_SETUP.catalogueAndKnowledge') }}
          </h2>
          <RouterLink
            class="text-n-brand underline-offset-4 hover:underline focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
            :to="accountScopedRoute('plugent_catalogue')"
          >
            {{ t('PLUGENT_SETUP.openCatalogue') }}
          </RouterLink>
          <ShopFields
            :key="'fields-' + accountId"
            :account-id="accountId"
            @updated="shopFields = $event"
          />
          <KnowledgeIntake
            :fields="shopFields"
            :timezone="savedZone"
            :key="accountId"
            :account-id="accountId"
            :working="working"
            @publish="persistEntry"
          />
          <form
            id="knowledge-editor"
            class="grid gap-4"
            @submit.prevent="saveEntry"
            @input="
              event => {
                if (event.target.name !== 'ongoing')
                  entry.confirm_ongoing = false;
              }
            "
          >
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.entryKind') }}
              <select v-model="entry.kind" :class="fieldClass">
                <option
                  v-for="kind in knowledgeKinds"
                  :key="kind"
                  :value="kind"
                >
                  {{
                    t(`PLUGENT_SETUP.${kind === 'other' ? 'otherEntry' : kind}`)
                  }}
                </option>
              </select>
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.entryTitle') }}
              <input
                v-model="entry.title"
                :class="fieldClass"
                maxlength="200"
                required
              />
            </label>
            <label class="grid gap-2 text-sm font-medium text-n-slate-11">
              {{ t('PLUGENT_SETUP.entryBody') }}
              <textarea
                v-model="entry.body"
                :class="fieldClass"
                rows="4"
                maxlength="8000"
                required
              />
            </label>
            <label
              class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
            >
              <input
                v-model="entry.active"
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
              />
              {{ t('PLUGENT_SETUP.active') }}
            </label>
            <label
              class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
              ><input
                v-model="entry.private_entry"
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
              />
              {{ t('PLUGENT_SETUP.privateEntry') }}</label
            >
            <label
              class="flex min-h-11 items-center gap-3 text-sm text-n-slate-12"
              ><input
                v-model="entry.timed_offer"
                type="checkbox"
                class="h-4 w-4 shrink-0 accent-n-brand"
              />
              {{ t('PLUGENT_SETUP.timedOffer') }}</label
            >
            <KnowledgeScope
              :entry="entry"
              :account-id="accountId"
              :fields="shopFields"
              :timezone="savedZone"
              @patch="Object.assign(entry, $event)"
            />
            <label>
              {{ t('PLUGENT_SETUP.offerEnd') }}
              <input
                v-model="entry.expires_at"
                type="datetime-local"
                :required="
                  entry.timed_offer ||
                  reviewFlags(entry.title + ' ' + entry.body).timedOffer
                "
                :class="fieldClass"
              />
            </label>
            <label
              v-if="entry.active && !entry.private_entry && !entry.expires_at"
            >
              <input
                v-model="entry.confirm_ongoing"
                type="checkbox"
                name="ongoing"
                required
              />
              {{ t('PLUGENT_SETUP.ongoing') }}
            </label>
            <label>
              {{ t('PLUGENT_SETUP.knowledgeCategory') }}
              <input
                v-model="entry.category"
                :class="fieldClass"
                maxlength="100"
                :disabled="!!entry.catalogue_item_id"
              />
            </label>
            <label>
              {{ t('PLUGENT_SETUP.knowledgeAliases') }}
              <input
                v-model="entry.aliases"
                :class="fieldClass"
                maxlength="640"
              />
            </label>
            <label>
              {{ t('PLUGENT_SETUP.knowledgeProduct') }}
              <input
                v-model.number="entry.catalogue_item_id"
                type="number"
                min="1"
                :class="fieldClass"
                :disabled="!!entry.category"
              />
            </label>
            <div class="flex gap-2">
              <Button
                class="min-h-11"
                type="submit"
                :disabled="working"
                :label="t('PLUGENT_SETUP.saveEntry')"
              />
              <Button
                v-if="entry.id"
                class="min-h-11"
                type="button"
                variant="ghost"
                :label="t('PLUGENT_SETUP.cancelEdit')"
                @click="entry = emptyEntry()"
              />
            </div>
          </form>
          <ul v-if="entries.length" class="divide-y divide-n-weak">
            <li
              v-for="item in entries"
              :key="item.id"
              class="flex items-center justify-between gap-3 py-2"
            >
              <div>
                <p>{{ item.title }}</p>
                <p class="text-sm text-n-slate-11">
                  {{ publicationLabel(item) }}
                </p>
              </div>
              <Button
                class="min-h-11"
                type="button"
                variant="ghost"
                :disabled="working"
                :label="t('PLUGENT_SETUP.editEntry')"
                @click="editEntry(item)"
              />
            </li>
          </ul>
          <Button
            v-if="nextKnowledgeCursor"
            class="min-h-11"
            type="button"
            variant="ghost"
            :disabled="working"
            :label="t('PLUGENT_SETUP.loadMore')"
            @click="loadMore"
          />
          <p class="text-sm text-n-slate-11">
            {{ t('PLUGENT_SETUP.readiness') }}
          </p>
          <Button
            class="min-h-11"
            type="button"
            :disabled="working"
            :label="t('PLUGENT_SETUP.continue')"
            @click="goTo(4)"
          />
        </template>

        <template v-else>
          <h2 class="text-base font-semibold text-n-slate-12">
            {{ t('PLUGENT_SETUP.review') }}
          </h2>
          <p>{{ t('PLUGENT_SETUP.future') }}</p>
          <ul v-if="profile.readiness">
            <li>
              {{ t('PLUGENT_SETUP.checkCatalogue') }} ·
              {{
                t(
                  profile.readiness.catalogue
                    ? 'PLUGENT_SETUP.readyYes'
                    : 'PLUGENT_SETUP.readyNo'
                )
              }}
            </li>
            <li>
              {{ t('PLUGENT_SETUP.checkKnowledge') }} ·
              {{
                t(
                  profile.readiness.knowledge
                    ? 'PLUGENT_SETUP.readyYes'
                    : 'PLUGENT_SETUP.readyNo'
                )
              }}
            </li>
          </ul>
          <p v-if="profile.completed" role="status">
            {{ t('PLUGENT_SETUP.completed') }}
          </p>
          <Button
            v-else
            class="min-h-11"
            type="button"
            :disabled="working"
            :label="t('PLUGENT_SETUP.finish')"
            @click="goTo(4, true)"
          />
        </template>

        <Button
          v-if="profile.step > 1"
          class="min-h-11"
          type="button"
          variant="ghost"
          :disabled="working"
          :label="t('PLUGENT_SETUP.back')"
          @click="goTo(profile.step - 1)"
        />
      </section>
    </div>
  </main>
</template>
