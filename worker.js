const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Range, Content-Type',
  'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges'
};

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const reqUrl = new URL(request.url);
    const targetParam = reqUrl.searchParams.get('url');
    if (!targetParam) {
      return new Response('Missing url parameter', { status: 400, headers: CORS_HEADERS });
    }

    let targetUrl;
    try {
      targetUrl = new URL(targetParam);
    } catch {
      return new Response('Invalid target url', { status: 400, headers: CORS_HEADERS });
    }

    if (targetUrl.protocol !== 'http:' && targetUrl.protocol !== 'https:') {
      return new Response('Unsupported protocol', { status: 400, headers: CORS_HEADERS });
    }

    const upstreamHeaders = new Headers({ 'User-Agent': 'IPTVSmartersPro' });
    const range = request.headers.get('Range');
    if (range) upstreamHeaders.set('Range', range);

    const response = await fetch(targetUrl.toString(), {
      method: request.method === 'HEAD' ? 'HEAD' : 'GET',
      headers: upstreamHeaders,
      redirect: 'follow'
    });

    const newHeaders = new Headers(response.headers);
    Object.entries(CORS_HEADERS).forEach(([k, v]) => newHeaders.set(k, v));

    const contentType = (response.headers.get('Content-Type') || '').toLowerCase();
    const isPlaylist =
      targetUrl.pathname.toLowerCase().endsWith('.m3u8') ||
      contentType.includes('mpegurl');

    // إعادة كتابة الروابط داخل قوائم HLS (.m3u8) لتمر عبر البروكسي نفسه
    if (isPlaylist && response.ok && request.method !== 'HEAD') {
      const proxyOrigin = `${reqUrl.origin}${reqUrl.pathname}`;
      const baseUrl = response.url || targetUrl.toString();
      const text = await response.text();
      const rewritten = text
        .split('\n')
        .map((line) => {
          const trimmed = line.trim();
          if (!trimmed || trimmed.startsWith('#')) return line;
          try {
            const abs = new URL(trimmed, baseUrl).toString();
            return `${proxyOrigin}?url=${encodeURIComponent(abs)}`;
          } catch {
            return line;
          }
        })
        .join('\n');

      newHeaders.delete('Content-Length');
      return new Response(rewritten, { status: response.status, headers: newHeaders });
    }

    return new Response(response.body, {
      status: response.status,
      headers: newHeaders
    });
  }
};
