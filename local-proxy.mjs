import http from 'node:http';
import { Readable } from 'node:stream';

const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.HOST || '127.0.0.1';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, HEAD, OPTIONS',
  'Access-Control-Allow-Headers': 'Range, Content-Type',
  'Access-Control-Expose-Headers': 'Content-Length, Content-Range, Accept-Ranges'
};

function sendText(res, status, message) {
  res.writeHead(status, { ...CORS_HEADERS, 'Content-Type': 'text/plain; charset=utf-8' });
  res.end(message);
}

function rewritePlaylist(text, baseUrl, proxyOrigin) {
  const wrap = (raw) => `${proxyOrigin}?url=${encodeURIComponent(new URL(raw, baseUrl).toString())}`;
  return text
    .split('\n')
    .map((line) => {
      const trimmed = line.trim();
      if (!trimmed) return line;
      if (trimmed.startsWith('#')) {
        // إعادة كتابة روابط المفاتيح والخرائط داخل وسوم HLS إن وُجدت
        return line.replace(/URI="([^"]+)"/g, (match, uri) => {
          try {
            return `URI="${wrap(uri)}"`;
          } catch {
            return match;
          }
        });
      }
      try {
        return wrap(trimmed);
      } catch {
        return line;
      }
    })
    .join('\n');
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, CORS_HEADERS);
    res.end();
    return;
  }

  if (req.method !== 'GET' && req.method !== 'HEAD') {
    sendText(res, 405, 'Method Not Allowed');
    return;
  }

  const proto = String(req.headers['x-forwarded-proto'] || 'http').split(',')[0].trim();
  const hostHeader = String(req.headers['x-forwarded-host'] || req.headers.host || `${HOST}:${PORT}`).split(',')[0].trim();
  const reqUrl = new URL(req.url || '/', `${proto}://${hostHeader}`);
  const targetParam = reqUrl.searchParams.get('url');

  if (!targetParam) {
    sendText(res, 400, 'Missing url parameter. Example: /?url=http://example.com');
    return;
  }

  let targetUrl;
  try {
    targetUrl = new URL(targetParam);
  } catch {
    sendText(res, 400, 'Invalid target url');
    return;
  }

  if (targetUrl.protocol !== 'http:' && targetUrl.protocol !== 'https:') {
    sendText(res, 400, 'Unsupported protocol');
    return;
  }

  const controller = new AbortController();
  res.on('close', () => {
    if (!res.writableEnded) controller.abort();
  });

  try {
    const upstreamHeaders = {
      'User-Agent': 'IPTVSmartersPro',
      'Accept-Encoding': 'identity'
    };
    if (req.headers.range) upstreamHeaders.Range = req.headers.range;

    const upstream = await fetch(targetUrl.toString(), {
      method: req.method,
      headers: upstreamHeaders,
      redirect: 'follow',
      signal: controller.signal
    });

    const safePath = targetUrl.origin + targetUrl.pathname;
    console.log(`[proxy] ${req.method} ${safePath} -> ${upstream.status}`);

    const hadEncoding = upstream.headers.has('content-encoding');
    const outHeaders = {};
    upstream.headers.forEach((value, key) => {
      const lower = key.toLowerCase();
      if (lower === 'transfer-encoding' || lower === 'content-encoding') return;
      // تجنب تكرار ترويسات CORS (مثل *, *) عند وجودها مسبقاً من السيرفر الأصلي
      if (lower.startsWith('access-control-')) return;
      // عند فك ضغط الاستجابة تلقائياً في Node fetch يصبح content-length غير مطابق
      if (hadEncoding && lower === 'content-length') return;
      outHeaders[lower] = value;
    });
    Object.assign(outHeaders, CORS_HEADERS);

    const contentType = (upstream.headers.get('content-type') || '').toLowerCase();
    const isPlaylist =
      targetUrl.pathname.toLowerCase().endsWith('.m3u8') ||
      contentType.includes('mpegurl');

    if (isPlaylist && upstream.ok && req.method !== 'HEAD') {
      const bodyText = await upstream.text();
      const proxyOrigin = `${proto}://${hostHeader}${reqUrl.pathname}`;
      const rewritten = rewritePlaylist(bodyText, upstream.url || targetUrl.toString(), proxyOrigin);
      delete outHeaders['content-length'];
      res.writeHead(upstream.status, outHeaders);
      res.end(rewritten);
      return;
    }

    res.writeHead(upstream.status, outHeaders);
    if (!upstream.body || req.method === 'HEAD') {
      res.end();
      return;
    }

    const nodeStream = Readable.fromWeb(upstream.body);
    nodeStream.on('error', () => {
      if (!res.headersSent) sendText(res, 502, 'Upstream stream error');
      else res.destroy();
    });
    nodeStream.pipe(res);
  } catch (err) {
    if (err.name === 'AbortError') return;
    sendText(res, 502, `Proxy fetch failed: ${err.message}`);
  }
});

server.listen(PORT, HOST, () => {
  console.log(`Cinema Party local proxy listening on http://${HOST}:${PORT}/`);
});
