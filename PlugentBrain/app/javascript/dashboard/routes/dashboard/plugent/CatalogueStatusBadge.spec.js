import { describe, expect, it } from 'vitest';
import { mount } from '@vue/test-utils';
import CatalogueStatusBadge from './CatalogueStatusBadge.vue';

describe('CatalogueStatusBadge', () => {
  it('renders out of stock when stock is 0 in English and Bangla', () => {
    const en = mount(CatalogueStatusBadge, {
      props: { kind: 'stock', stock: 0, locale: 'en' },
    });
    expect(en.attributes('data-state')).toBe('out_of_stock');
    expect(en.text()).toContain('Out of stock');

    const bn = mount(CatalogueStatusBadge, {
      props: { kind: 'stock', stock: 0, locale: 'bn' },
    });
    expect(bn.attributes('data-state')).toBe('out_of_stock');
    expect(bn.text()).toContain('মজুত নেই');
  });

  it('renders low stock when count is within threshold', () => {
    const wrapper = mount(CatalogueStatusBadge, {
      props: { kind: 'stock', stock: 2, lowStockThreshold: 3 },
    });
    expect(wrapper.attributes('data-state')).toBe('low_stock');
    expect(wrapper.text()).toContain('Low stock · 2');
  });

  it('renders in stock when count exceeds threshold', () => {
    const wrapper = mount(CatalogueStatusBadge, {
      props: { kind: 'stock', stock: 12 },
    });
    expect(wrapper.attributes('data-state')).toBe('in_stock');
    expect(wrapper.text()).toContain('In stock · 12');
  });

  it('renders unknown stock cleanly for null, empty, or negative values', () => {
    for (const stock of [null, undefined, '', -1]) {
      const wrapper = mount(CatalogueStatusBadge, {
        props: { kind: 'stock', stock },
      });
      expect(wrapper.attributes('data-state')).toBe('unknown');
      expect(wrapper.text()).toContain('Stock unknown');
    }
  });

  it('renders visible and hidden status pills', () => {
    const visible = mount(CatalogueStatusBadge, {
      props: { kind: 'visibility', status: 'visible' },
    });
    expect(visible.attributes('data-state')).toBe('visible');
    expect(visible.text()).toContain('Visible');

    const hidden = mount(CatalogueStatusBadge, {
      props: { kind: 'visibility', status: 'hidden' },
    });
    expect(hidden.attributes('data-state')).toBe('hidden');
    expect(hidden.text()).toContain('Hidden');
  });
});
