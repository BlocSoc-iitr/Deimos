import { defineConfig } from '@playwright/test';

const port = Number(process.env.PORT ?? 5100);
const backend = `http://localhost:${port}`;
const website = `http://localhost:${port + 1}`;

export default defineConfig({
  testDir: 'tests',
  use: { baseURL: website },
  webServer: [
    {
      command: 'node ../backend/tests/start.js',
      env: { PORT: `${port}`, TEST_SCHEMA: 'test_website' },
      url: `${backend}/api/health`,
    },
    {
      command: `npx next build && npx next start -p ${port + 1}`,
      env: { BACKEND_ORIGIN: backend, NEXT_PUBLIC_API_URL: '' },
      url: website,
      timeout: 180_000,
    },
  ],
});
