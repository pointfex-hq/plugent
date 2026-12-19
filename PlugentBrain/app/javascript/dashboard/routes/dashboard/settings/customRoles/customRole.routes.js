import { frontendURL } from '../../../../helper/URLHelper';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/custom-roles/list'),
      alias: frontendURL('accounts/:accountId/settings/custom-roles'),
      name: 'custom_roles_list',
      redirect: to => ({ name: 'plugent_setup', params: { accountId: to.params.accountId } }),
    },
  ],
};
