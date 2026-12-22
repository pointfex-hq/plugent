import { flushPromises, RouterLinkStub, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import AnswerPreview from './AnswerPreview.vue';
import { createWorkspaceRecord, getWorkspace } from './workspaceApi';

const state = vi.hoisted(() => ({ accountId: null, isAdmin: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: state.accountId,
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: state.isAdmin }),
}));
vi.mock('./workspaceApi', () => ({ getWorkspace: vi.fn(), createWorkspaceRecord: vi.fn() }));

const snapshot = (items = [], delivery = null) => ({
  data: {
    data: {
      published: {
        items,
        knowledge: [{ id: 5, title: 'Hours', body: 'Open until 18:00.' }],
        delivery,
      },
      owner: {
        hidden_item_count: 1,
        unpublished_knowledge_count: 1,
        unavailable_knowledge_count: 0,
        gaps: [],
        delivery_fee_gaps: [],
      },
      meta: { next_item_cursor: null, next_knowledge_cursor: null },
    },
  },
});

let wrapper;
beforeEach(() => {
  state.accountId = ref(1);
  state.isAdmin = ref(true);
});
afterEach(() => wrapper?.unmount());

it('shows published facts and owner gaps without fetching on lost owner access', async () => {
  getWorkspace.mockResolvedValueOnce(
    snapshot([
      {
        id: 3,
        name: 'Lamp',
        price_bdt: '990.00',
        stock_state: 'in_stock',
        fields: [],
        missing: [],
      },
    ])
  );
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  expect(wrapper.text()).toContain('Lamp');
  expect(wrapper.text()).toContain('990.00');
  expect(wrapper.text()).toContain('Example reply from published facts');
  expect(wrapper.text()).toContain('Lamp: 990.00. Availability: In stock.');
  expect(wrapper.text()).toContain('Open until 18:00.');
  expect(wrapper.text()).toContain('1 hidden items');
  expect(getWorkspace).toHaveBeenCalledWith(1, 'answer_preview', {
    params: {},
  });

  await wrapper.get('select').setValue('bn');
  expect(wrapper.text()).toContain('Plugent কী উত্তর দিতে পারে?');
  expect(wrapper.text()).toContain('প্রকাশিত তথ্য থেকে নমুনা উত্তর');
  expect(wrapper.text()).toContain('Lamp: 990.00। প্রাপ্যতা: স্টকে আছে।');

  state.isAdmin.value = false;
  await flushPromises();
  expect(wrapper.find('main').exists()).toBe(false);
  expect(getWorkspace).toHaveBeenCalledTimes(1);
});

it('ignores a previous shop response after account switch', async () => {
  let finishOld;
  getWorkspace.mockImplementationOnce(
    () =>
      new Promise(resolve => {
        finishOld = resolve;
      })
  );
  getWorkspace.mockResolvedValueOnce(snapshot([]));
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  state.accountId.value = 2;
  await flushPromises();
  finishOld(
    snapshot([
      { id: 7, name: 'Old private shop fact', fields: [], missing: [] },
    ])
  );
  await flushPromises();
  expect(wrapper.text()).not.toContain('Old private shop fact');
  expect(getWorkspace).toHaveBeenCalledTimes(2);
});

it('keeps example replies within the public price and availability projection', async () => {
  getWorkspace.mockResolvedValueOnce(
    snapshot([
      {
        id: 8,
        name: 'Custom table',
        price_mode: 'quote',
        price_bdt: null,
        stock: 17,
        stock_state: 'unknown',
        fields: [],
        missing: ['stock'],
      },
    ])
  );
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  await wrapper.get('select').setValue('en');

  expect(wrapper.text()).toContain(
    'Custom table: Ask for a quote. Availability: Unknown.'
  );
  expect(wrapper.text()).not.toContain('17');
});

it('shows configured delivery facts and links to the settings editor', async () => {
  getWorkspace.mockResolvedValueOnce(
    snapshot([], {
      revision: 2,
      mode: 'zoned',
      fees: { inside_dhaka: '0.00', outside_dhaka: '120.00' },
    })
  );
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();

  expect(wrapper.text()).toContain('Published delivery fees');
  expect(wrapper.text()).toContain('Inside Dhaka');
  expect(wrapper.text()).toContain('0.00');
  const link = wrapper
    .findAllComponents(RouterLinkStub)
    .find(item => item.text() === 'Edit delivery settings');
  expect(link.props('to')).toMatchObject({
    name: 'plugent_setup',
    query: { section: 'settings' },
    hash: '#business-settings',
  });

  await wrapper.get('select').setValue('bn');
  expect(wrapper.text()).toContain('প্রকাশিত ডেলিভারি ফি');
  expect(wrapper.text()).toContain('ঢাকার ভেতরে');
});

it('keeps drafts separate and requires fresh review after a stale publish', async () => {
  const page = snapshot([]);
  page.data.data.owner.draft = {
    items: [{ id: 3, name: 'Draft lamp', price_bdt: '88', stock_state: 'in_stock', fields: [] }],
    knowledge: [],
  };
  page.data.data.owner.review = 'review-token';
  getWorkspace.mockResolvedValueOnce(page);
  createWorkspaceRecord.mockRejectedValueOnce({ response: { status: 409 } });
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  expect(wrapper.text()).toContain('Draft lamp');
  await wrapper.get('[data-testid="publish"]').trigger('click');
  await flushPromises();
  expect(createWorkspaceRecord).toHaveBeenCalledWith(1, 'answer_preview', { review: 'review-token' });
  expect(wrapper.find('[data-testid="publish"]').exists()).toBe(false);
  expect(wrapper.get('[role="status"]').text()).toMatch(/Refresh|রিফ্রেশ/);
});

it('requires review of the last page before allowing publication', async () => {
  const page = name => {
    const data = snapshot([]);
    data.data.data.owner.details = { fields: [], scheduled: [] };
    data.data.data.owner.draft = {
      items: [{ id: name, name, price_bdt: '22', stock_state: 'in_stock', fields: [] }],
      knowledge: [],
    };
    return data;
  };
  const first = page('First item');
  first.data.data.owner.continuation = 'signed-page';
  const last = page('Last item');
  last.data.data.owner.review = 'final-token';
  getWorkspace.mockResolvedValueOnce(first).mockResolvedValueOnce(last);
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  expect(wrapper.find('[data-testid="publish"]').exists()).toBe(false);
  await wrapper.get('[data-testid="next-review"]').trigger('click');
  await flushPromises();
  expect(wrapper.text()).toContain('First item');
  expect(wrapper.text()).toContain('Last item');
  expect(wrapper.find('[data-testid="publish"]').exists()).toBe(true);
});

it.each([
  [
    { enabled: true, waiting_count: 3 },
    'Meaning search: 3 published records are waiting to be indexed. Keyword search already finds them.',
    'অর্থ মিলিয়ে খোঁজা: 3টি প্রকাশিত তথ্য ইনডেক্স হওয়ার অপেক্ষায় আছে।',
  ],
  [
    { enabled: true, waiting_count: 0 },
    'Meaning search is up to date with the published view.',
    'অর্থ মিলিয়ে খোঁজা প্রকাশিত তথ্যের সাথে হালনাগাদ আছে।',
  ],
  [
    { enabled: false },
    'Meaning search is off. Plugent finds answers by keyword and spelling.',
    'অর্থ মিলিয়ে খোঁজা বন্ধ আছে।',
  ],
])(
  'shows meaning search status %j in English and Bangla',
  async (status, english, bangla) => {
    const page = snapshot();
    page.data.data.owner.meaning_search = status;
    getWorkspace.mockResolvedValueOnce(page);
    wrapper = shallowMount(AnswerPreview, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });
    await flushPromises();
    await wrapper.get('select').setValue('en');
    const line = () =>
      wrapper.get('[data-testid="meaning-search-status"]').text();
    expect(line()).toBe(english);
    await wrapper.get('select').setValue('bn');
    expect(line()).toContain(bangla);
  }
);

it('shows no meaning search status when the summary has none', async () => {
  getWorkspace.mockResolvedValueOnce(snapshot());
  wrapper = shallowMount(AnswerPreview, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  expect(wrapper.find('[data-testid="meaning-search-status"]').exists()).toBe(
    false
  );
});
