import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';
import vm from 'node:vm';
import { isUnregisteredToken } from '../supabase/functions/_shared/fcm.ts';

function loadHandler(name, { fetch, createClient = () => ({}), env = {}, sourcePath }) {
  let handler;
  const source = readFileSync(new URL(sourcePath ?? `../supabase/functions/${name}/index.ts`, import.meta.url), 'utf8')
    .replace(/^import .*;\r?$/gm, '');
  vm.runInNewContext(stripTypeScriptTypes(source), {
    Deno: {
      env: { get: key => env[key] ?? ({ SUPABASE_URL: 'https://example.test', SUPABASE_ANON_KEY: 'public', SUPABASE_SERVICE_ROLE_KEY: 'server' })[key] },
      serve: callback => { handler = callback; },
    },
    fetch, createClient, TextDecoder, TextEncoder, Request, Response, URL, AbortSignal, setTimeout, atob,
  });
  return handler;
}

test('FCM payload errors preserve tokens while UNREGISTERED removes them', () => {
  for (const status of ['INVALID_ARGUMENT', 'NOT_FOUND', 'PERMISSION_DENIED']) {
    assert.equal(isUnregisteredToken({ error: { status } }), false);
  }
  assert.equal(isUnregisteredToken({ error: { details: [{
    '@type': 'type.googleapis.com/google.firebase.fcm.v1.FcmError', errorCode: 'UNREGISTERED',
  }] } }), true);
});

test('account purge verifies copied public images before removing the originals and finalizing', async () => {
  const steps = [];
  const handler = loadHandler('account-purge', {
    env: { CRON_SECRET: 'test-cron' },
    createClient: () => ({
      rpc: async name => {
        steps.push(name);
        if (name === 'internal_claim_account_deletions') return { data: [{ user_id: 'user', lease_token: 'lease' }] };
        if (name === 'internal_deletion_objects') return { data: [
          { id: 'photo', bucket_id: 'content-images', path: 'user/photo.png', keep_public: true },
          { id: 'private', bucket_id: 'content-images', path: 'user/private.png', keep_public: false },
        ] };
        return {};
      },
      storage: { from: () => ({
        copy: async () => { steps.push('copy'); return {}; },
        remove: async paths => { steps.push(`remove:${paths[0]}`); return {}; },
      }) },
    }),
  });
  assert.equal((await handler(new Request('https://example.test', { method: 'POST' }))).status, 401);
  const response = await handler(new Request('https://example.test', { method: 'POST', headers: { 'x-cron-secret': 'test-cron' } }));
  assert.deepEqual(await response.json(), { completed: 1, failed: 0 });
  assert.deepEqual(steps, ['internal_claim_account_deletions', 'internal_deletion_objects', 'copy',
    'internal_relocate_deletion_image', 'remove:user/photo.png', 'remove:user/private.png', 'internal_complete_account_deletion']);
});

test('account purge preserves original images and queues retry when copying cannot be verified', async () => {
  let retried = false;
  const handler = loadHandler('account-purge', {
    env: { CRON_SECRET: 'test-cron' },
    createClient: () => ({
      rpc: async name => {
        if (name === 'internal_claim_account_deletions') return { data: [{ user_id: 'user', lease_token: 'lease' }] };
        if (name === 'internal_deletion_objects') return { data: [{ id: 'photo', bucket_id: 'content-images', path: 'user/photo.png', keep_public: true }] };
        if (name === 'internal_relocate_deletion_image') return { error: { message: 'retained_copy_missing' } };
        assert.equal(name, 'internal_fail_account_deletion');
        retried = true;
        return {};
      },
      storage: { from: () => ({
        copy: async () => ({ error: { message: 'Network error' } }),
        remove: async () => { throw Error('The original must remain'); },
      }) },
    }),
  });
  const response = await handler(new Request('https://example.test', { method: 'POST', headers: { 'x-cron-secret': 'test-cron' } }));
  assert.deepEqual(await response.json(), { completed: 0, failed: 1 });
  assert.equal(retried, true);
});

test('AI rejects oversized streamed JSON even without a content-length header', async () => {
  const handler = loadHandler('support-ai', { fetch: () => { throw Error('Unexpected provider call'); } });
  const request = new Request('https://example.test', { method: 'POST', body: JSON.stringify({ message: 'a'.repeat(9000) }) });
  assert.equal(request.headers.has('content-length'), false);
  assert.equal((await handler(request)).status, 413);
  for (const body of ['null', '[]', 'not JSON']) {
    assert.equal((await handler(new Request('https://example.test', { method: 'POST', body }))).status, 400);
  }
});

test('crawler keeps successful feeds, limits concurrency and rejects oversized feeds', async () => {
  let active = 0;
  let maximum = 0;
  let calls = 0;
  let saved = [];
  const handler = loadHandler('news-crawler', {
    env: { CRON_SECRET: 'test-cron' },
    createClient: () => ({ from: () => ({ upsert: rows => {
      saved = rows;
      return { select: async () => ({ data: rows.map((_, id) => ({ id })) }) };
    } }) }),
    fetch: async (_url, options) => {
      assert.ok(options.signal);
      const current = calls++;
      maximum = Math.max(maximum, ++active);
      await new Promise(resolve => setTimeout(resolve, 1));
      active--;
      if (current === 0) return new Response('a'.repeat(2 * 1024 * 1024 + 1));
      if (current === 1) throw Error('Source offline');
      return new Response(`<rss><item><title>Harur civic update</title><link>https://example.test/story</link><guid>feed-specific-${current}</guid><source>Local publisher</source><pubDate>${new Date().toUTCString()}</pubDate></item></rss>`);
    },
  });
  assert.equal((await handler(new Request('https://example.test', { method: 'POST' }))).status, 401);
  assert.equal(calls, 0);
  const response = await handler(new Request('https://example.test', { method: 'POST', headers: { 'x-cron-secret': 'test-cron' } }));
  assert.equal(response.status, 200);
  assert.equal(saved.length, 2);
  assert.deepEqual(Array.from(saved, row => row.language).sort(), ['en', 'ta']);
  assert.ok(maximum <= 2);
  const result = await response.json();
  assert.equal(Object.values(result.feeds).filter(value => value === 'feed_unavailable').length, 2);
});
