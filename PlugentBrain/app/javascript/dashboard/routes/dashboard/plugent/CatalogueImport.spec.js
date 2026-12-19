import { flushPromises, mount } from '@vue/test-utils';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import CatalogueImport from './CatalogueImport.vue';

const mocks = vi.hoisted(() => ({
  account: null,
  create: vi.fn(),
  get: vi.fn(),
  replace: vi.fn(),
}));

vi.mock('dashboard/composables/useAccount', async () => {
  const { ref } = await import('vue');
  mocks.account = ref(1);
  return {
    useAccount: () => ({
      accountId: mocks.account,
      route: { query: {} },
      accountScopedRoute: name => ({ name }),
    }),
  };
});
vi.mock('vue-router', () => ({
  useRouter: () => ({ replace: mocks.replace }),
}));
vi.mock('./workspaceApi', () => ({
  createWorkspaceRecord: mocks.create,
  getWorkspace: mocks.get,
}));
vi.mock('./usePlugentLocale', () => ({
  usePlugentLocale: () => ({ t: key => key }),
}));

const fields = {
  headers: ['Product', 'Mode', 'Amount'],
  suggestions: { Product: 'name' },
  fields: ['name', 'price_mode', 'price_bdt'],
  required_fields: ['name', 'price_mode'],
  template_key: 'other',
  template_version: 1,
};
const staged = {
  preview_id: '01234567-0123-0123-0123-012345678901',
  valid_count: 1,
  accepted: [
    {
      row: 2,
      name: 'Panjabi',
      sku: null,
      values: {
        kind: 'product',
        name: 'Panjabi',
        sku: null,
        price_mode: 'fixed',
        price_bdt: '1250.50',
        stock: 0,
        custom_fields: { material: 'Cotton' },
      },
    },
  ],
  notes: [{ row: 3, field: 'stock', code: 'invalid_value', warning: false }],
};

function renderImport() {
  return mount(CatalogueImport, {
    global: {
      stubs: {
        Button: {
          props: ['label', 'disabled', 'type'],
          template:
            '<button :type="type" :disabled="disabled">{{ label }}</button>',
        },
        RouterLink: true,
        ShopFields: true,
      },
    },
  });
}

async function chooseFile(wrapper) {
  const file = new File(['Product,Mode,Amount'], 'sample.csv', {
    type: 'text/csv',
  });
  const input = wrapper.get('input[type=file]');
  Object.defineProperty(input.element, 'files', { value: [file] });
  await input.trigger('change');
  return file;
}

function button(wrapper, label) {
  return wrapper.findAll('button').find(node => node.text() === label);
}

async function mapColumns(wrapper) {
  await button(wrapper, 'PLUGENT_IMPORT.map').trigger('click');
  await flushPromises();
}

describe('Catalogue CSV mapping', () => {
  beforeEach(() => {
    mocks.create.mockReset();
    mocks.get.mockReset();
    mocks.replace.mockReset();
    mocks.account.value = 1;
  });

  it('submits the owner mapping and confirms only the server preview', async () => {
    mocks.create
      .mockResolvedValueOnce({ data: { data: fields } })
      .mockResolvedValueOnce({ data: { data: staged } })
      .mockResolvedValueOnce({
        data: { data: { created_count: 1, item_ids: [2] } },
      });
    const wrapper = renderImport();
    const file = await chooseFile(wrapper);
    await mapColumns(wrapper);
    expect(mocks.create.mock.calls[0][1]).toBe('catalogue/import/headers');
    expect(mocks.create.mock.calls[0][2].get('file')).toBe(file);

    expect(
      button(wrapper, 'PLUGENT_IMPORT.previewMapped').element.disabled
    ).toBe(true);
    expect(wrapper.get('select[aria-label="Product"]').element.value).toBe('name');
    await wrapper.get('select[aria-label="Mode"]').setValue('price_mode');
    await wrapper.get('select[aria-label="Amount"]').setValue('price_bdt');
    await wrapper
      .get('form[aria-labelledby="catalogue-import-mapping"]')
      .trigger('submit');
    await flushPromises();

    const [account, path, payload] = mocks.create.mock.calls[1];
    expect([account, path]).toEqual([1, 'catalogue/import/preview']);
    expect(payload.get('file')).toBe(file);
    expect(JSON.parse(payload.get('mapping'))).toEqual({
      name: 'Product',
      price_mode: 'Mode',
      price_bdt: 'Amount',
    });
    expect(wrapper.text()).toContain('1250.50');
    expect(wrapper.text()).toContain('Cotton');
    expect(wrapper.text()).toContain('PLUGENT_IMPORT.notes.invalid_value');

    await wrapper.get('input[type=checkbox]').setValue(true);
    await button(wrapper, 'PLUGENT_IMPORT.confirm').trigger('click');
    await flushPromises();
    expect(mocks.create.mock.calls[2]).toEqual([
      1,
      'catalogue/import/confirm',
      { preview_id: staged.preview_id, confirmed: true, visible_rows: [2] },
    ]);
    expect(wrapper.text()).toContain('PLUGENT_IMPORT.imported');
    wrapper.unmount();
  });

  it('keeps manual decisions when the field editor finishes loading', async () => {
    mocks.create.mockResolvedValueOnce({
      data: { data: structuredClone(fields) },
    });
    const wrapper = renderImport();
    await chooseFile(wrapper);
    await mapColumns(wrapper);
    await wrapper.get('select[aria-label="Product"]').setValue('name');
    const editor = wrapper.getComponent({ name: 'ShopFields' }).vm;
    const field = {
      storage_key: 'f_example',
      publication: 'draft',
      definition: { label: 'Mode', kind: 'attribute' },
    };
    editor.$emit('updated', [field]);
    editor.$emit('created', field);
    await flushPromises();
    expect(wrapper.get('select[aria-label="Mode"]').element.value).toBe('f_example');
    await flushPromises();
    expect(wrapper.get('select[aria-label="Product"]').element.value).toBe(
      'name'
    );
    wrapper.unmount();
  });

  it('shows mapping errors without allowing confirmation', async () => {
    mocks.create.mockRejectedValueOnce({
      response: { data: { error: { message: 'Duplicate headers' } } },
    });
    const wrapper = renderImport();
    await chooseFile(wrapper);
    await mapColumns(wrapper);
    expect(wrapper.get('[role=alert]').text()).toBe('Duplicate headers');
    expect(button(wrapper, 'PLUGENT_IMPORT.confirm')).toBeUndefined();
    wrapper.unmount();
  });

  it('discards headers arriving after a shop switch', async () => {
    let finish;
    mocks.create.mockImplementationOnce(
      () =>
        new Promise(resolve => {
          finish = resolve;
        })
    );
    const wrapper = renderImport();
    await chooseFile(wrapper);
    await button(wrapper, 'PLUGENT_IMPORT.map').trigger('click');
    mocks.account.value = 2;
    finish({ data: { data: fields } });
    await flushPromises();
    expect(wrapper.find('select').exists()).toBe(false);
    expect(button(wrapper, 'PLUGENT_IMPORT.map').element.disabled).toBe(true);
    wrapper.unmount();
  });
});
