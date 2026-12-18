import http from 'node:http';
const routes = [['/rest/v1', 3001], ['/auth/v1', 9999]];
const storage = new Map();
http.createServer((req, res) => {
  const cors = { 'access-control-allow-origin': req.headers.origin || '*', 'access-control-allow-credentials': 'true',
    'access-control-allow-headers': req.headers['access-control-request-headers'] || '*',
    'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS', 'access-control-expose-headers': 'content-range, x-total-count' };
  if (req.method === 'OPTIONS') { res.writeHead(204, cors); return res.end(); }
  if (req.url.startsWith('/storage/v1')) {
    let body = []; req.on('data', c => body.push(c)); req.on('end', () => {
      storage.set(req.url, Buffer.concat(body).length);
      res.writeHead(200, {'content-type':'application/json','access-control-allow-origin':'*'});
      res.end(JSON.stringify({ Key: req.url.replace('/storage/v1/object/',''), Id: 'stub' }));
    }); return;
  }
  const r = routes.find(([p]) => req.url.startsWith(p));
  if (!r) { res.writeHead(404); return res.end(); }
  const path = req.url.slice(r[0].length) || '/';
  const p = http.request({ host: '127.0.0.1', port: r[1], path, method: req.method, headers: { ...req.headers, host: '127.0.0.1' } }, pr => { const h = { ...pr.headers }; for (const k of Object.keys(h)) if (k.startsWith('access-control-')) delete h[k]; res.writeHead(pr.statusCode, { ...h, ...cors }); if (pr.statusCode >= 400) { let e=[]; pr.on('data',c=>e.push(c)); pr.on('end',()=>console.log(pr.statusCode, req.method, req.url.slice(0,160), Buffer.concat(e).toString().slice(0,200))); } pr.pipe(res); });
  p.on('error', e => { res.writeHead(502); res.end(String(e)); });
  req.pipe(p);
}).listen(54321, () => console.log('gateway on 54321'));
