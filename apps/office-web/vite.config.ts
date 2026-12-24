import react from '@vitejs/plugin-react';
import { EventEmitter } from 'node:events';
import type { ClientRequest, IncomingMessage } from 'node:http';
import { defineConfig, loadEnv } from 'vite';

export default defineConfig(({ mode }) => {
  const env = loadEnv(mode, '.', 'JAHEZ_');
  const target = env.JAHEZ_DEV_API_TARGET || 'http://127.0.0.1:3000';
  return {
    plugins: [react()],
    server: {
      proxy: {
        '/api/v1': {
          target, changeOrigin: true,
          configure(proxy) {
            if (!(proxy instanceof EventEmitter)) return;
            proxy.on('proxyReq', (outgoing: ClientRequest, incoming: IncomingMessage) => {
              const loopback = /^(localhost|127\.0\.0\.1|\[::1\])(?::\d+)?$/;
              const host = incoming.headers.host ?? '';
              const origin = incoming.headers.origin;
              if (incoming.url?.startsWith('/api/v1/auth/office/') && loopback.test(host) &&
                (origin === `http://${host}` || origin === `https://${host}`)) {
                outgoing.setHeader('Origin', new URL(target).origin);
              }
            });
          },
        },
        '/socket.io/': { target, changeOrigin: true, ws: true },
      },
    },
  };
});
