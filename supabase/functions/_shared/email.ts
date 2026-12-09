import { sendBrevoEmail } from './brevo.ts';

type OtpEmail = { to: string; subject: string; html: string };

export async function sendOtpEmail(message: OtpEmail): Promise<boolean> {
  const provider = Deno.env.get('OTP_EMAIL_PROVIDER') ?? 'brevo';
  if (provider === 'brevo') return sendBrevoEmail(message);
  if (provider !== 'smtp2go') return false;

  const key = Deno.env.get('SMTP2GO_API_KEY');
  const sender = Deno.env.get('SMTP2GO_SENDER_EMAIL');
  const name = Deno.env.get('SMTP2GO_SENDER_NAME') ?? 'MyHarur';
  if (!key || !sender) return false;

  try {
    const response = await fetch('https://api.smtp2go.com/v3/email/send', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Smtp2go-Api-Key': key },
      body: JSON.stringify({
        sender: `${name} <${sender}>`,
        to: [message.to],
        subject: message.subject,
        html_body: message.html,
      }),
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return false;
    const result = await response.json();
    // SMTP2GO can report rejected recipients inside a successful HTTP response.
    return result?.data?.succeeded === 1 && result?.data?.failed === 0 &&
      !result?.data?.error && !result?.data?.error_code &&
      (!result?.data?.failures || result.data.failures.length === 0);
  } catch {
    return false;
  }
}
