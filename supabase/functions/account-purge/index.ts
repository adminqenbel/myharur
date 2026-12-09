import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

type Deletion = { user_id: string; lease_token: string };
type StoredObject = { id: string; bucket_id: string; path: string; keep_public: boolean };

Deno.serve(async request => {
  if (request.method !== 'POST') return Response.json({ error: 'method_not_allowed' }, { status: 405 });
  const secret = Deno.env.get('CRON_SECRET');
  const supplied = request.headers.get('x-cron-secret') ?? '';
  let difference = (secret?.length ?? 0) ^ supplied.length;
  for (let index = 0; index < (secret?.length ?? 0); index++) {
    difference |= secret!.charCodeAt(index) ^ (supplied.charCodeAt(index) || 0);
  }
  if (!secret || difference !== 0) return Response.json({ error: 'unauthorized' }, { status: 401 });
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
    global: { fetch: (url, options) => fetch(url, { ...options, signal: AbortSignal.timeout(10000) }) },
  });
  const { data, error } = await db.rpc('internal_claim_account_deletions');
  if (error) return Response.json({ error: 'claim_failed' }, { status: 500 });
  let completed = 0;
  let failed = 0;
  for (const account of (data ?? []) as Deletion[]) {
    const args = { p_user_id: account.user_id, p_lease: account.lease_token };
    try {
      const objects = await db.rpc('internal_deletion_objects', args);
      if (objects.error) throw new Error('objects_failed');
      for (const object of (objects.data ?? []) as StoredObject[]) {
        const bucket = db.storage.from(object.bucket_id);
        if (object.keep_public) {
          // A stable destination makes a retry reuse a previously completed copy.
          await bucket.copy(object.path, `retained/${object.id}`);
          const moved = await db.rpc('internal_relocate_deletion_image', { ...args, p_object_id: object.id });
          if (moved.error) throw new Error('copy_not_verified');
        }
        const removed = await bucket.remove([object.path]);
        if (removed.error) throw new Error('remove_failed');
      }
      const result = await db.rpc('internal_complete_account_deletion', args);
      if (result.error) throw new Error('completion_failed');
      completed++;
    } catch {
      failed++;
      await db.rpc('internal_fail_account_deletion', args);
    }
  }
  return Response.json({ completed, failed });
});
