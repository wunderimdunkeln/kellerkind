// Strava token service for Kellerkind (Cloudflare Worker).
//
// Holds the Strava client secret so it never has to be compiled into the
// app. The app sends only grant_type + code (sign-in) or grant_type +
// refresh_token (renewal); the worker adds client_id and client_secret and
// forwards the request to Strava unchanged otherwise.
//
// Secrets (set with `wrangler secret put`, never in this file):
//   STRAVA_CLIENT_ID, STRAVA_CLIENT_SECRET

const STRAVA_TOKEN_URL = 'https://www.strava.com/oauth/token';

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname !== '/token') return text('Not found', 404);
    if (request.method !== 'POST') return text('Method not allowed', 405);

    let form;
    try {
      form = await request.formData();
    } catch {
      return text('Bad request', 400);
    }

    const grantType = form.get('grant_type');
    const body = new URLSearchParams({
      client_id: env.STRAVA_CLIENT_ID,
      client_secret: env.STRAVA_CLIENT_SECRET,
      grant_type: grantType ?? '',
    });
    if (grantType === 'authorization_code') {
      const code = form.get('code');
      if (!code) return text('code missing', 400);
      body.set('code', code);
    } else if (grantType === 'refresh_token') {
      const refresh = form.get('refresh_token');
      if (!refresh) return text('refresh_token missing', 400);
      body.set('refresh_token', refresh);
    } else {
      return text('unsupported grant_type', 400);
    }

    const res = await fetch(STRAVA_TOKEN_URL, { method: 'POST', body });
    // Pass Strava's answer through (tokens on success, error JSON otherwise).
    return new Response(res.body, {
      status: res.status,
      headers: {
        'content-type': res.headers.get('content-type') ?? 'application/json',
        'cache-control': 'no-store',
      },
    });
  },
};

function text(message, status) {
  return new Response(message, { status });
}
