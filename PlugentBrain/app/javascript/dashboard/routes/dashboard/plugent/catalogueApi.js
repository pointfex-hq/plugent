/* global axios */

const catalogueUrl = accountId =>
  `/api/v1/accounts/${accountId}/plugent/catalogue`;

export const listCatalogue = (accountId, cursor) =>
  axios.get(catalogueUrl(accountId), { params: { cursor } });

export const addCatalogueItem = (accountId, item) =>
  axios.post(catalogueUrl(accountId), item);
