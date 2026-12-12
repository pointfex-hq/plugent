import { flushPromises, RouterLinkStub, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import Catalogue from './Catalogue.vue';
import { addCatalogueItem, listCatalogue } from './catalogueApi';

const state = vi.hoisted(() => ({ accountId: null, isAdmin: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: state.accountId,
    accountScopedRoute: name => ({
      name,
      params: { accountId: state.accountId.value },
    }),
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: state.isAdmin }),
}));
vi.mock('./catalogueApi', () => ({
  listCatalogue: vi.fn(),
  addCatalogueItem: vi.fn(),
}));

const response = rows => ({
  data: { data: rows, meta: { next_cursor: null } },
});
let wrapper;

function mountCatalogue() {
  wrapper = shallowMount(Catalogue, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  return wrapper;
}

beforeEach(() => {
  state.accountId = ref(1);
  state.isAdmin = ref(true);
});

afterEach(() => wrapper?.unmount());

it('submits the decimal price as text and renders the saved item', async () => {
  listCatalogue
    .mockResolvedValueOnce(response([]))
    .mockResolvedValueOnce(
      response([
        { id: 1, name: 'Cotton shirt', kind: 'product', price_bdt: '650.00' },
      ])
    );
  addCatalogueItem.mockResolvedValue({});
  const view = mountCatalogue();
  await flushPromises();

  const inputs = view.findAll('form input');
  await inputs[0].setValue('Cotton shirt');
  await inputs[2].setValue('650.00');
  await view.get('form').trigger('submit');
  await flushPromises();

  expect(addCatalogueItem).toHaveBeenCalledWith(
    1,
    expect.objectContaining({
      name: 'Cotton shirt',
      price_bdt: '650.00',
      stock: null,
    })
  );
  expect(view.getComponent(RouterLinkStub).props('to')).toMatchObject({
    name: 'plugent_catalogue_import',
  });
  expect(view.text()).toContain('Item saved.');
  expect(view.get('tbody').text()).toContain('Cotton shirt');
});

it('discards a previous shop response and keeps the view read-only for Staff', async () => {
  let finishPrevious;
  listCatalogue.mockImplementationOnce(
    () =>
      new Promise(resolve => {
        finishPrevious = resolve;
      })
  );
  listCatalogue.mockResolvedValueOnce(response([]));
  const view = mountCatalogue();

  state.accountId.value = 2;
  state.isAdmin.value = false;
  await flushPromises();
  finishPrevious(
    response([{ id: 1, name: 'Private shop item', kind: 'product' }])
  );
  await flushPromises();

  expect(view.text()).toContain('This shop has no catalogue items yet.');
  expect(view.text()).not.toContain('Private shop item');
  expect(view.find('form').exists()).toBe(false);
  expect(view.findComponent(RouterLinkStub).exists()).toBe(false);
});
