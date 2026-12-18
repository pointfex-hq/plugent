import { mount, flushPromises, shallowMount } from '@vue/test-utils';
import Setup from './Setup.vue';
import ShopFields from './ShopFields.vue';
import {
  getWorkspace,
  createWorkspaceRecord,
  updateWorkspace,
} from './workspaceApi';

vi.mock('./workspaceApi', () => ({
  getWorkspace: vi.fn(),
  createWorkspaceRecord: vi.fn(),
  updateWorkspace: vi.fn(),
}));
vi.mock('./usePlugentLocale', () => ({
  usePlugentLocale: () => ({ t: key => key }),
}));

it('creates a draft and publishes only on a separate revision-checked action', async () => {
  getWorkspace.mockResolvedValue({ data: { data: [] } });
  const definition = { label: 'Depth', meaning: 'Bore', type: 'text' };
  const draft = { id: 8, revision: 1, publication: 'draft', definition };
  createWorkspaceRecord.mockResolvedValue({ data: { data: draft } });
  updateWorkspace.mockResolvedValue({
    data: { data: { ...draft, publication: 'published', revision: 2 } },
  });
  const wrapper = mount(ShopFields, { props: { accountId: 9 } });
  await flushPromises();
  await wrapper.get('[name="label"]').setValue('Depth');
  await wrapper.get('[name="meaning"]').setValue('Bore');
  await wrapper.get('form').trigger('submit');
  await flushPromises();
  expect(createWorkspaceRecord).toHaveBeenCalledWith(9, 'shop_fields', {
    definition: expect.objectContaining(definition),
  });
  expect(updateWorkspace).not.toHaveBeenCalled();
  await wrapper.get('[data-action="publish"]').trigger('click');
  await flushPromises();
  expect(updateWorkspace).toHaveBeenCalledWith(9, 'shop_fields/8', {
    revision: 1,
    publication: 'published',
  });
  expect(wrapper.text()).toContain('PLUGENT_SETUP.published');
  wrapper.unmount();
});

it('drops a late shop response and offers reload on a stale edit', async () => {
  let finish;
  getWorkspace.mockImplementationOnce(
    () =>
      new Promise(resolve => {
        finish = resolve;
      })
  );
  const row = {
    id: 4,
    revision: 2,
    publication: 'published',
    definition: { label: 'Depth' },
  };
  getWorkspace.mockResolvedValueOnce({ data: { data: [row] } });
  const wrapper = mount(ShopFields, { props: { accountId: 7 } });
  await wrapper.setProps({ accountId: 8 });
  await flushPromises();
  finish({
    data: { data: [{ ...row, definition: { label: 'Foreign field' } }] },
  });
  await flushPromises();
  expect(wrapper.text()).not.toContain('Foreign field');
  updateWorkspace.mockRejectedValueOnce({ response: { status: 409 } });
  await wrapper.findAll('article button')[1].trigger('click');
  await flushPromises();
  expect(wrapper.get('[role="alert"]').text()).toContain(
    'PLUGENT_SETUP.reload'
  );
  wrapper.unmount();
});

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  return {
    useAccount: () => ({ accountId: ref(9), accountScopedRoute: name => name }),
  };
});
vi.mock('dashboard/components-next/button/Button.vue', () => ({
  default: { template: '<button />' },
}));

it('opens blank settings and leaves an unset fee blank when changing tone', async () => {
  const responses = {
    setup: { revision: 0, step: 1 },
    templates: [],
    settings: {
      revision: 0,
      delivery_fee_bdt: null,
      assistant_channel_overrides: {},
    },
    knowledge: [],
  };
  getWorkspace.mockImplementation((shop, path) =>
    Promise.resolve({ data: { data: responses[path], meta: {} } })
  );
  updateWorkspace.mockResolvedValueOnce({
    data: { data: { revision: 1, template_key: 'blank', step: 2 } },
  });
  const wrapper = shallowMount(Setup, {
    global: { stubs: { RouterLink: true } },
  });
  await flushPromises();
  expect(wrapper.get('select').element.value).toBe('blank');
  await wrapper.get('form').trigger('submit');
  await flushPromises();
  expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  updateWorkspace.mockResolvedValueOnce({ data: { data: responses.settings } });
  await wrapper.get('form').trigger('submit');
  await flushPromises();
  expect(updateWorkspace).toHaveBeenLastCalledWith(
    9,
    'settings',
    expect.objectContaining({ delivery_fee_bdt: null, tone: 'professional' })
  );
  wrapper.unmount();
});
