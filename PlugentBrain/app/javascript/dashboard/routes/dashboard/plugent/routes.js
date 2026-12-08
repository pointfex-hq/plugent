export const catalogueRoute = {
  path: 'plugent/catalogue',
  name: 'plugent_catalogue',
  component: () => import('./Catalogue.vue'),
  meta: { permissions: ['administrator', 'agent'] },
};
