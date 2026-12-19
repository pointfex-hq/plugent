export const setupRoute = {
  path: 'plugent/setup',
  name: 'plugent_setup',
  component: () => import('./Setup.vue'),
  meta: { permissions: ['administrator'] },
};

export const catalogueImportRoute = {
  path: 'plugent/catalogue/import',
  name: 'plugent_catalogue_import',
  component: () => import('./CatalogueImport.vue'),
  meta: { permissions: ['administrator'] },
};

export const catalogueDetailsRoute = {
  path: 'plugent/catalogue/:itemId',
  name: 'plugent_catalogue_details',
  component: () => import('./CatalogueDetails.vue'),
  meta: { permissions: ['administrator'] },
};

export const catalogueRoute = {
  path: 'plugent/catalogue',
  name: 'plugent_catalogue',
  component: () => import('./Catalogue.vue'),
  meta: { permissions: ['administrator'] },
};

export const testChatRoute = {
  path: 'plugent/test-chat',
  name: 'plugent_test_chat',
  component: () => import('./TestChat.vue'),
  meta: { permissions: ['administrator'] },
};

export const answerPreviewRoute = {
  path: 'plugent/answer-preview',
  name: 'plugent_answer_preview',
  component: () => import('./AnswerPreview.vue'),
  meta: { permissions: ['administrator'] },
};
