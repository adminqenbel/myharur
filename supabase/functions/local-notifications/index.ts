import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { accessToken, isUnregisteredToken, type ServiceAccount } from '../_shared/fcm.ts';

const towns = [
  { id: 'harur', lat: '12.0624', lon: '78.4983', en: 'Harur', ta: 'அரூர்' },
  { id: 'dharmapuri', lat: '12.1357', lon: '78.1584', en: 'Dharmapuri', ta: 'தருமபுரி' },
];

function secretMatches(expected: string, received: string): boolean {
  if (expected.length !== received.length) return false;
  let difference = 0;
  for (let i = 0; i < expected.length; i++) difference |= expected.charCodeAt(i) ^ received.charCodeAt(i);
  return difference === 0;
}

function insideWeatherWindow(): boolean {
  const local = new Date(Date.now() + 330 * 60_000);
  const minutes = local.getUTCHours() * 60 + local.getUTCMinutes();
  return (minutes >= 480 && minutes < 540) || (minutes >= 1110 && minutes < 1170);
}

function deliveryTtl(): number {
  const local = new Date(Date.now() + 330 * 60_000);
  const seconds = local.getUTCHours() * 3600 + local.getUTCMinutes() * 60 + local.getUTCSeconds();
  return Math.max(0, Math.min(1800, 22 * 3600 - seconds));
}

async function weatherSummaries(): Promise<Record<string, { en: string; ta: string }>> {
  if (!insideWeatherWindow()) return {};
  const summaries: Record<string, { en: string; ta: string }> = {};
  const params = new URLSearchParams({
    latitude: towns.map((t) => t.lat).join(','),
    longitude: towns.map((t) => t.lon).join(','),
    current: 'temperature_2m',
    timezone: 'Asia/Kolkata',
    forecast_days: '1',
  });
  try {
    const reply = await fetch(`https://api.open-meteo.com/v1/forecast?${params}`, {
      signal: AbortSignal.timeout(7000),
    });
    if (!reply.ok) return summaries;
    const forecasts = await reply.json();
    if (!Array.isArray(forecasts) || forecasts.length !== towns.length) return summaries;
    for (const [i, town] of towns.entries()) {
      const current = forecasts[i]?.current;
      const measuredAt = Date.parse(`${current?.time}+05:30`);
      const age = Date.now() - measuredAt;
      if (!Number.isFinite(age) || age < -30 * 60_000 || age > 90 * 60_000 ||
          typeof current?.temperature_2m !== 'number' || !Number.isFinite(current.temperature_2m)) continue;
      const degrees = Math.round(current.temperature_2m);
      summaries[town.id] = {
        en: `${town.en} · ${degrees} °C. See today's forecast in MyHarur.`,
        ta: `${town.ta} · ${degrees} °C. இன்றைய வானிலையை MyHarur-ல் பாருங்கள்.`,
      };
    }
  } catch {
    // If today's data is unavailable, the next scheduled run can fill the slot.
  }
  return summaries;
}

type Delivery = { id: string; inbox_id: string; token: string; title: string; body: string };

Deno.serve(async (request) => {
  if (request.method !== 'POST') return Response.json({ error: 'method_not_allowed' }, { status: 405 });
  const secret = Deno.env.get('CRON_SECRET');
  if (!secret || !secretMatches(secret, request.headers.get('x-cron-secret') ?? '')) {
    return Response.json({ error: 'unauthorized' }, { status: 401 });
  }
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });
  const { error: prepareError } = await db.rpc('internal_local_prepare', { p_weather: await weatherSummaries() });
  if (prepareError) return Response.json({ error: 'prepare_failed' }, { status: 500 });

  const { data: flags, error: flagsError } = await db.from('module_flags').select('enabled').eq('module','local_push').single();
  if (flagsError) return Response.json({ error: 'flag_read_failed' }, { status: 500 });
  if (!flags.enabled) return Response.json({ sent: 0, reason: 'push_disabled' });
  const raw = Deno.env.get('FIREBASE_SERVICE_ACCOUNT');
  if (!raw) return Response.json({ sent: 0, reason: 'push_not_configured' });
  let account: ServiceAccount;
  try {
    account = JSON.parse(raw);
    if (!account.project_id || !account.client_email || !account.private_key) throw new Error('incomplete');
  } catch {
    return Response.json({ error: 'bad_service_account' }, { status: 500 });
  }
  const { data: claimed, error: claimError } = await db.rpc('internal_local_claim');
  if (claimError) return Response.json({ error: 'claim_failed' }, { status: 500 });

  const batch: Delivery[] = claimed ?? [];
  if (!batch.length) return Response.json({ sent: 0, attempted: 0 });
  const access = await accessToken(account).catch(() => null);
  if (!access) return Response.json({ error: 'fcm_auth_failed' }, { status: 502 });
  const endpoint = `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(account.project_id)}/messages:send`;
  let sent = 0;
  for (let i = 0; i < batch.length; i += 20) {
    const ttl = deliveryTtl();
    if (ttl === 0) break;
    const complete: string[] = [];
    const dead: string[] = [];
    await Promise.all(batch.slice(i, i + 20).map(async (delivery) => {
      try {
        const result = await fetch(endpoint, {
          method: 'POST',
          signal: AbortSignal.timeout(8500),
          headers: { Authorization: `Bearer ${access}`, 'Content-Type': 'application/json' },
          body: JSON.stringify({
            message: {
              token: delivery.token,
              notification: { title: delivery.title.slice(0, 100), body: delivery.body.slice(0, 160) },
              data: { route: 'local_inbox', inbox_id: delivery.inbox_id },
              android: { priority: 'NORMAL', ttl: `${ttl}s`, notification: { tag: delivery.inbox_id } },
            },
          }),
        });
        if (result.ok) complete.push(delivery.id);
        else if (isUnregisteredToken(await result.json().catch(() => ({})))) dead.push(delivery.token);
      } catch {
        // Keep the delivery pending for the next scheduled retry.
      }
    }));
    if (complete.length) {
      const { error } = await db.rpc('internal_local_complete', { p_sent: complete });
      if (error) return Response.json({ error: 'acknowledgement_failed' }, { status: 500 });
      sent += complete.length;
    }
    if (dead.length) await db.rpc('internal_drop_tokens', { p_tokens: dead });
  }
  return Response.json({ sent, attempted: batch.length });
});
