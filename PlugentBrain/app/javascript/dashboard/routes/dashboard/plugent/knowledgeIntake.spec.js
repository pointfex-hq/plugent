import { flushPromises, shallowMount } from '@vue/test-utils';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import KnowledgeIntake from './KnowledgeIntake.vue';
import Setup from './Setup.vue';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';

const routeState = vi.hoisted(() => ({ query: {} }));

vi.mock('./workspaceApi', () => ({
  createWorkspaceRecord: vi.fn(),
  getWorkspace: vi.fn(),
}));

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');

  return {
    useAccount: () => ({
      accountId: ref(1),
      accountScopedRoute: vi.fn(),
      route: { query: routeState.query },
    }),
  };
});

vi.mock('./usePlugentLocale', () => ({
  usePlugentLocale: () => ({ t: key => key }),
}));
import {
  catalogueConflict,
  highlightKnowledge,
  knowledgeFields,
  shopTime,
  proposeKnowledge,
  reviewFlags,
} from './knowledgeIntake';

describe('knowledge intake', () => {
  beforeEach(() => {
    createWorkspaceRecord.mockReset();
    routeState.query = {};
  });
  it('preserves the original lines beside editable proposals and highlights dates', () => {
    const rows = proposeKnowledge(
      'Offer: 20% ends 12/10\n\nHours: Open at 09:00'
    );
    expect(rows).toHaveLength(2);
    expect(rows[0]).toMatchObject({
      original: 'Offer: 20% ends 12/10',
      title: 'Offer',
      body: '20% ends 12/10',
      timed_offer: true,
    });
    expect(highlightKnowledge(rows[0].original)).toContain('12/10');
    expect(highlightKnowledge('১২/১০ পর্যন্ত')).toContain('১২/১০');
  });

  it('flags private details and claims that must be checked against the catalogue', () => {
    expect(reviewFlags('Bonus until Friday').timedOffer).toBe(true);
    expect(reviewFlags('শেষ ০২/০১/২০২৭').timedOffer).toBe(true);
    expect(reviewFlags('Open until 18:00').timedOffer).toBe(false);
    const [note] = proposeKnowledge('Contact: owner@example.invalid');
    expect(note.private_entry).toBe(true);
    expect(reviewFlags('Stock is 3')).toMatchObject({
      catalogueClaim: true,
      likelyPrivate: false,
    });
  });

  it('combines local drafts for review and splits edited lines without publishing', async () => {
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper
      .get('textarea')
      .setValue('Open weekends\nNo repairs on Sunday');
    await wrapper.findAll('form')[0].trigger('submit');
    await flushPromises();
    await wrapper.findAll('form')[1].findAll('button')[1].trigger('click');
    expect(wrapper.findAll('form')).toHaveLength(2);
    expect(wrapper.findAll('textarea')[1].element.value).toContain(
      'No repairs on Sunday'
    );
    await wrapper.findAll('form')[1].get('button').trigger('click');
    expect(wrapper.findAll('form')).toHaveLength(3);
    expect(wrapper.emitted('publish')).toBeUndefined();
    wrapper.unmount();
  });

  it('flags conflicting claims against live records for the selected product', () => {
    expect(
      catalogueConflict('দাম ৩০০, stock 4', { price_bdt: '300.00', stock: 5 })
    ).toBe(true);
    expect(
      catalogueConflict('দাম ৩০০, stock 4', { price_bdt: '300.00', stock: 4 })
    ).toBe(false);
  });

  it('reviews the original and emits only the edited publication fields', async () => {
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper.get('textarea').setValue('Opening: Open at 10');
    await wrapper.findAll('form')[0].trigger('submit');
    expect(wrapper.text()).toContain('Opening: Open at');
    await wrapper.findAll('textarea')[1].setValue('Open at 11');
    await wrapper.findAll('form')[1].trigger('submit');
    expect(wrapper.emitted('publish')).toBeUndefined();
    await wrapper
      .get('select[aria-label="PLUGENT_SETUP.reviewDecision"]')
      .setValue('publish');
    await wrapper.get('input[name="ongoing"]').setValue(true);
    await wrapper.findAll('form')[1].trigger('submit');
    const [payload, afterSave] = wrapper.emitted('publish')[0];
    expect(payload).toMatchObject({
      title: 'Opening',
      body: 'Open at 11',
      review_decision: 'publish',
    });
    expect(payload).not.toHaveProperty('original');
    expect(payload).not.toHaveProperty('active');
    expect(payload).not.toHaveProperty('private_entry');
    afterSave();
    await wrapper.vm.$nextTick();
    expect(wrapper.findAll('form')).toHaveLength(1);
  });

  it('shows the screened server drafts when the model is unavailable', async () => {
    createWorkspaceRecord.mockResolvedValue({
      data: {
        data: proposeKnowledge('Supplier margin is private'),
        meta: { manual_fallback: true },
      },
    });
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper.get('textarea').setValue('Supplier margin is private');
    await wrapper.findAllComponents({ name: 'Button' })[1].trigger('click');
    await flushPromises();

    expect(createWorkspaceRecord).toHaveBeenCalledWith(
      1,
      'knowledge/suggestions',
      { body: 'Supplier margin is private' }
    );
    expect(wrapper.text()).toContain('PLUGENT_SETUP.suggestionFallback');
    expect(wrapper.findAll('form')).toHaveLength(2);
    expect(wrapper.emitted('publish')).toBeUndefined();
  });

  it('allows explicit private and inactive saves and discards unapproved drafts', async () => {
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper
      .get('textarea')
      .setValue('Supplier ledger: 30%\nClosed schedule\nUnused note');
    await wrapper.findAll('form')[0].trigger('submit');
    await flushPromises();
    const fields = wrapper.findAll(
      'select[aria-label="PLUGENT_SETUP.reviewDecision"]'
    );
    await fields[0].setValue('private');
    await fields[1].setValue('inactive');
    await wrapper.findAll('form')[1].trigger('submit');
    await wrapper.findAll('form')[2].trigger('submit');

    const reject = wrapper
      .findAllComponents({ name: 'Button' })
      .filter(
        button => button.props('label') === 'PLUGENT_SETUP.rejectProposal'
      );
    await reject[2].trigger('click');
    expect(wrapper.findAll('form')).toHaveLength(3);
    expect(
      wrapper.emitted('publish').map(([entry]) => entry.review_decision)
    ).toEqual(['private', 'inactive']);
  });

  it('requires acknowledgement before publishing a flagged proposal', async () => {
    createWorkspaceRecord.mockResolvedValue({
      data: {
        data: [
          {
            ...proposeKnowledge('Price is 300')[0],
            review_flags: ['ambiguous_amount'],
          },
        ],
        meta: { manual_fallback: true },
      },
    });
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper.get('textarea').setValue('Price is 300');
    await wrapper.findAll('form')[0].trigger('submit');
    await flushPromises();

    await wrapper
      .get('select[aria-label="PLUGENT_SETUP.reviewDecision"]')
      .setValue('publish');
    await wrapper.get('input[name="ongoing"]').setValue(true);
    await wrapper.findAll('form')[1].trigger('submit');
    expect(wrapper.emitted('publish')).toBeUndefined();
    const checkbox = wrapper.get('input[name="review-acknowledged"]');
    await checkbox.setValue(true);
    await wrapper.findAll('textarea')[1].setValue('Price is 350');
    expect(checkbox.element.checked).toBe(false);
    expect(wrapper.get('input[name="ongoing"]').element.checked).toBe(false);
    await wrapper.get('input[name="ongoing"]').setValue(true);
    await checkbox.setValue(true);
    await wrapper.findAll('form')[1].trigger('submit');
    expect(wrapper.emitted('publish')[0][0]).toMatchObject({
      review_decision: 'publish',
      body: 'Price is 350',
    });
  });

  it('discards pending suggestions when the shop changes', async () => {
    let resolve;
    createWorkspaceRecord.mockImplementationOnce(
      () =>
        new Promise(done => {
          resolve = done;
        })
    );
    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    await wrapper.get('textarea').setValue('Alpha offers Sunday collection');
    await wrapper.findAll('form')[0].trigger('submit');
    await wrapper.setProps({ accountId: 2 });
    resolve({
      data: {
        data: proposeKnowledge('Alpha offers Sunday collection'),
        meta: { manual_fallback: true },
      },
    });
    await flushPromises();
    expect(wrapper.get('textarea').element.value).toBe('');
    expect(wrapper.findAll('form')).toHaveLength(1);
    expect(wrapper.emitted('publish')).toBeUndefined();
  });

  it('distinguishes a published note with a hidden product in Setup', async () => {
    const rows = {
      setup: { step: 3 },
      templates: [],
      settings: {},
      knowledge: [
        {
          id: 1,
          title: 'Visible product policy',
          publication_status: 'published',
          assistant_eligible: true,
        },
        {
          id: 2,
          title: 'Hidden product policy',
          publication_status: 'published',
          assistant_eligible: false,
        },
      ],
    };
    getWorkspace.mockImplementation((_account, path) =>
      Promise.resolve({
        data: { data: rows[path], meta: { next_cursor: null } },
      })
    );
    const wrapper = shallowMount(Setup, {
      global: { stubs: { RouterLink: true } },
    });

    try {
      await flushPromises();
      const badges = wrapper
        .findAll('li > div > p:nth-child(2)')
        .map(node => node.text());
      expect(badges).toEqual([
        'PLUGENT_SETUP.knowledgePublished',
        'PLUGENT_SETUP.knowledgePublishedUnavailable',
      ]);
    } finally {
      wrapper.unmount();
      getWorkspace.mockReset();
    }
  });

  it('opens a published answer directly from the answer preview link', async () => {
    routeState.query = { knowledge_id: '99' };
    getWorkspace.mockImplementation((_account, path, options) => {
      const row = {
        id: 99,
        kind: 'policy',
        title: 'Returns',
        body: 'Bring the receipt.',
        aliases: [],
      };
      const data = {
        setup: { step: 1, template_key: 'blank' },
        templates: [],
        settings: { shop_timezone: 'Asia/Dhaka' },
        knowledge: options?.params?.cursor === '98' ? [row] : [],
      }[path];
      return Promise.resolve({ data: { data, meta: { next_cursor: null } } });
    });
    const wrapper = shallowMount(Setup, {
      global: { stubs: { RouterLink: true } },
    });
    try {
      await flushPromises();
      expect(getWorkspace).toHaveBeenCalledWith(1, 'knowledge', {
        params: { cursor: '98' },
      });
      expect(wrapper.get('#knowledge-editor input').element.value).toBe(
        'Returns'
      );
    } finally {
      wrapper.unmount();
      getWorkspace.mockReset();
    }
  });

  it('opens business settings from the answer preview delivery link', async () => {
    routeState.query = { section: 'settings' };
    getWorkspace.mockImplementation((_account, path) => {
      const data = {
        setup: { step: 1, template_key: 'blank' },
        templates: [],
        settings: {
          shop_timezone: 'Asia/Dhaka',
          fulfillment_method: 'delivery',
          assistant_channel_overrides: { test_chat: {} },
        },
        knowledge: [],
      }[path];
      return Promise.resolve({ data: { data, meta: { next_cursor: null } } });
    });
    const wrapper = shallowMount(Setup, {
      global: { stubs: { RouterLink: true } },
    });
    try {
      await flushPromises();
      expect(wrapper.find('#business-settings').exists()).toBe(true);
      expect(wrapper.text()).toContain('PLUGENT_SETUP.deliveryFee');
    } finally {
      wrapper.unmount();
      getWorkspace.mockReset();
    }
  });

  it('round trips an explicit shop-local schedule without browser timezone drift', () => {
    const zone = 'Asia/Dhaka';
    const fields = knowledgeFields(
      { starts_at: '2026-12-20T09:00', expires_at: '2026-12-20T17:30' },
      zone
    );
    expect(fields.starts_at).toBe('2026-12-20T03:00:00.000Z');
    expect(shopTime(fields.expires_at, zone)).toBe('2026-12-20T17:30');
  });

  it('normalizes optional publishing fields without a provider', () => {
    expect(
      knowledgeFields({
        category: ' shirts ',
        publication_status: 'published',
        assistant_eligible: false,
        catalogue_item_id: '',
        expires_at: '',
      })
    ).toEqual({
      category: 'shirts',
      catalogue_item_id: null,
      expires_at: null,
    });
  });

  it('loads dismissed knowledge gaps and reopens one when requested by owner (F1)', async () => {
    getWorkspace.mockResolvedValue({
      data: {
        data: [
          { id: 1, topic: 'warranty', dismissed_at: null },
          { id: 2, topic: 'allergens', dismissed_at: '2026-12-15T10:00:00Z' },
        ],
      },
    });
    createWorkspaceRecord.mockResolvedValue({
      data: { data: { id: 2, topic: 'allergens', dismissed_at: null } },
    });

    const wrapper = shallowMount(KnowledgeIntake, { props: { accountId: 1 } });
    try {
      const loadBtn = wrapper
        .findAllComponents({ name: 'Button' })
        .find(b => b.props('label') === 'PLUGENT_SETUP.knowledgeGaps');
      await loadBtn.trigger('click');
      await flushPromises();

      expect(getWorkspace).toHaveBeenCalledWith(1, 'knowledge/gaps', {
        params: { include_dismissed: true },
      });
      const reopenBtn = wrapper
        .findAllComponents({ name: 'Button' })
        .find(b => b.props('label') === 'PLUGENT_SETUP.reopenGap');
      expect(reopenBtn).toBeDefined();
      await reopenBtn.trigger('click');
      await flushPromises();

      expect(createWorkspaceRecord).toHaveBeenCalledWith(
        1,
        'knowledge/gaps/2/reopen',
        {}
      );
      expect(
        wrapper
          .findAllComponents({ name: 'Button' })
          .find(b => b.props('label') === 'PLUGENT_SETUP.reopenGap')
      ).toBeUndefined();
    } finally {
      wrapper.unmount();
      getWorkspace.mockReset();
      createWorkspaceRecord.mockReset();
    }
  });
});
