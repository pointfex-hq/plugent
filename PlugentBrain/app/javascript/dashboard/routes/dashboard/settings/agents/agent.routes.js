import { frontendURL } from '../../../../helper/URLHelper';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/agents/list'),
      alias: frontendURL('accounts/:accountId/settings/agents'),
      name: 'agent_list',
      redirect: to => ({ name: 'plugent_setup', params: { accountId: to.params.accountId } }),
    },
  ],
};
