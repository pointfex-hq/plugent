<script setup>
import { ref } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import InboxMembersAPI from 'dashboard/api/inboxMembers';
import NextButton from 'dashboard/components-next/button/Button.vue';
import PageHeader from '../SettingsSubPageHeader.vue';

const route = useRoute();
const router = useRouter();
const owner = useMapGetter('getCurrentUser');
const saving = ref(false);

async function connectOwner() {
  if (saving.value) return;
  saving.value = true;
  const { accountId, inbox_id: inboxId } = route.params;
  try {
    await InboxMembersAPI.create({
      inbox_id: inboxId,
      user_ids: [owner.value.id],
    });
    if (route.params.accountId === accountId && route.params.inbox_id === inboxId) {
      await router.replace({
        name: 'settings_inbox_finish',
        params: { accountId, inbox_id: inboxId },
      });
    }
  } catch (error) {
    useAlert(error.message);
  } finally {
    saving.value = false;
  }
}
</script>

<template>
  <div class="col-span-6 p-6">
    <PageHeader
      :header-title="$t('INBOX_MGMT.CREATE_FLOW.AGENT.TITLE')"
      :header-content="$t('INBOX_MGMT.CREATE_FLOW.AGENT.BODY')"
    />
    <NextButton
      :is-loading="saving"
      :label="$t('INBOX_MGMT.CREATE_FLOW.AGENT.TITLE')"
      @click="connectOwner"
    />
  </div>
</template>
