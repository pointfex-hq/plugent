import { flushPromises, shallowMount } from '@vue/test-utils';
import { describe, expect, it, vi } from 'vitest';
import KnowledgeIntake from './KnowledgeIntake.vue';
import { createWorkspaceRecord } from './workspaceApi';

vi.mock('./workspaceApi', () => ({
  createWorkspaceRecord: vi.fn(),
  getWorkspace: vi.fn(),
}));

vi.mock('./usePlugentLocale', () => ({
  usePlugentLocale: () => ({ t: key => key }),
}));
import {
  catalogueConflict,
  highlightKnowledge,
  knowledgeFields,
  proposeKnowledge,
  reviewFlags,
} from './knowledgeIntake';

describe('knowledge intake', () => {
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
    const [note] = proposeKnowledge('Contact: owner@example.invalid');
    expect(note.private_entry).toBe(true);
    expect(reviewFlags('Stock is 3')).toMatchObject({
      catalogueClaim: true,
      likelyPrivate: false,
    });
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
    const [payload, afterSave] = wrapper.emitted('publish')[0];
    expect(payload).toMatchObject({
      title: 'Opening',
      body: 'Open at 11',
      active: true,
    });
    expect(payload).not.toHaveProperty('original');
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

  it('normalizes optional publishing fields without a provider', () => {
    expect(
      knowledgeFields({
        category: ' shirts ',
        catalogue_item_id: '',
        expires_at: '',
      })
    ).toEqual({
      category: 'shirts',
      catalogue_item_id: null,
      expires_at: null,
    });
  });
});
