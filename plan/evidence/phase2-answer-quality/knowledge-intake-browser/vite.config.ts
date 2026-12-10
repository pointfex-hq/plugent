import vue from '@vitejs/plugin-vue';
import yaml from '@rollup/plugin-yaml';
import { aliases, vueOptions } from '../vite.shared';

export default {
  plugins: [vue(vueOptions), yaml()],
  resolve: { alias: aliases },
  server: {
    host: '127.0.0.1',
    port: 3366,
    strictPort: true,
    proxy: { '/api': 'http://127.0.0.1:3356', '/auth': 'http://127.0.0.1:3356' },
  },
};
