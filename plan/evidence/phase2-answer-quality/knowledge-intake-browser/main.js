import './style.scss';
import { createApp, h } from 'vue';
import { createI18n } from 'vue-i18n';
import { createRouter, createWebHashHistory, RouterView } from 'vue-router';
import axios from 'axios';
import Setup from 'dashboard/routes/dashboard/plugent/Setup.vue';
import TestChat from 'dashboard/routes/dashboard/plugent/TestChat.vue';

window.axios = axios.create({ headers: window.fictionalOwnerHeaders });
const store = { getters: { getCurrentRole: 'administrator', 'accounts/getAccount': id => ({ id }) } };
const router = createRouter({
  history: createWebHashHistory(),
  routes: [
    { path: '/accounts/:accountId/plugent/setup', name: 'plugent_setup', component: Setup },
    { path: '/accounts/:accountId/plugent/test-chat', name: 'plugent_test_chat', component: TestChat },
    { path: '/accounts/:accountId/plugent/catalogue', name: 'plugent_catalogue', component: { render: () => null } },
  ],
});
const App = { render: () => h('main', { class: 'min-h-screen bg-n-solid-1 text-n-slate-12' }, [h(RouterView)]) };
const app = createApp(App);
app.config.globalProperties.$store = store;
app.use(router).use(createI18n({ legacy: false, locale: 'en' })).mount('#app');
