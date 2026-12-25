import { flushPromises, RouterLinkStub, shallowMount } from '@vue/test-utils';
import { ref } from 'vue';
import Catalogue from './Catalogue.vue';
import CatalogueDetails from './CatalogueDetails.vue';
import { getWorkspace, updateWorkspace } from './workspaceApi';
import { addCatalogueItem, listCatalogue } from './catalogueApi';

const state = vi.hoisted(() => ({ accountId: null, isAdmin: null }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: state.accountId,
    route: { params: { itemId: 3 } },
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

it('discards a previous shop response and clears the view when owner access is lost', async () => {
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

  expect(view.find('main').exists()).toBe(false);
  expect(view.text()).not.toContain('Private shop item');
  expect(view.find('form').exists()).toBe(false);
  expect(view.findComponent(RouterLinkStub).exists()).toBe(false);
});

it('does not fetch a catalogue without owner access', async () => {
  state.isAdmin.value = false;
  listCatalogue.mockClear();
  const view = mountCatalogue();
  await flushPromises();
  expect(listCatalogue).not.toHaveBeenCalled();
  expect(view.find('main').exists()).toBe(false);
});

it('starts a zero-price draft only after the owner confirms', async () => {
  listCatalogue.mockResolvedValue(response([]));
  addCatalogueItem.mockClear();
  const view = mountCatalogue();
  await flushPromises();
  const inputs = view.findAll('form input');
  await inputs[0].setValue('Patch');
  await inputs[2].setValue('0');
  await view.get('form').trigger('submit');
  expect(addCatalogueItem).not.toHaveBeenCalled();
  await view.get('[name="confirm_zero"]').setValue(true);
  await view.get('form').trigger('submit');
  expect(addCatalogueItem).toHaveBeenCalledWith(
    1,
    expect.objectContaining({ confirm_zero: true, status: 'hidden' })
  );
});

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('./workspaceApi', () => ({
  getWorkspace: vi.fn(),
  updateWorkspace: vi.fn(),
  createWorkspaceRecord: vi.fn(),
  deleteWorkspaceRecord: vi.fn(),
}));

it('updates only a changed title without sending coerced field values', async () => {
  const data = {
    id: 3,
    name: 'Swatch',
    kind: 'product',
    sku: 'X',
    price_mode: 'fixed',
    price_bdt: '12.00',
    stock: null,
    status: 'hidden',
    revision: 4,
    description: '',
    category: '',
    custom_fields: { warranty_months: 12, shade: '005', bundled: false },
    images: [],
    variants: [],
    readiness: [],
  };
  getWorkspace.mockResolvedValue({ data: { data } });
  updateWorkspace.mockResolvedValue({});
  wrapper = shallowMount(CatalogueDetails, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  await wrapper.get('form input').setValue('Sample');
  await wrapper.get('form').trigger('submit');
  await flushPromises();
  expect(updateWorkspace).toHaveBeenCalledWith(
    1,
    'catalogue/3',
    expect.objectContaining({ name: 'Sample', revision: 4, custom_fields: {} })
  );
});

it('translates an existing catalogue error when switching language', async () => {
  listCatalogue.mockRejectedValueOnce({
    response: {
      data: { error: { code: 'invalid_csv', message: 'Server message' } },
    },
  });
  const view = mountCatalogue();
  await flushPromises();
  const language = view.get('header select');
  await language.setValue('bn');
  await flushPromises();
  expect(view.get('[role=alert]').text()).toContain('সঠিক UTF-8 CSV');
  await language.setValue('en');
  await flushPromises();
  expect(view.get('[role=alert]').text()).toContain('Upload a valid UTF-8 CSV');
  expect(listCatalogue).toHaveBeenCalledTimes(1);
});
