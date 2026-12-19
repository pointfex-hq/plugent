/* global axios */

const url = (accountId, path) =>
  `/api/v1/accounts/${accountId}/plugent/${path}`;

export const getWorkspace = (accountId, path, options) =>
  axios.get(url(accountId, path), options);
export const updateWorkspace = (accountId, path, data) =>
  axios.patch(url(accountId, path), data);
export const deleteWorkspaceRecord = (
  accountId,
  path,
  data = undefined,
  options = {}
) => axios.delete(url(accountId, path), { ...options, data });

export const createWorkspaceRecord = (accountId, path, data, options) =>
  axios.post(url(accountId, path), data, options);
