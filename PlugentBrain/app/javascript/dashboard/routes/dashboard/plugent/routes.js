export const setupRoute = {
  path: 'plugent/setup',
  name: 'plugent_setup',
  component: () => import('./Setup.vue'),
  meta: { permissions: ['administrator'] },
};

export const catalogueRoute = {
  path: 'plugent/catalogue',
  name: 'plugent_catalogue',
  component: () => import('./Catalogue.vue'),
  meta: { permissions: ['administrator', 'agent'] },
};
