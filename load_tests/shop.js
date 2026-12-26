// Customers of the shop, as the API sees them. Start it with bin/load-test.
//
// Nine visits in ten only look around; the tenth signs in and orders. New visits keep coming at the same rate
// when the API gets slow, as real ones do, so waiting shows in the result.
import http from 'k6/http';
import { check, sleep } from 'k6';
import exec from 'k6/execution';

const API = `${__ENV.BASE_URL}/api/v1`;
const PRODUCTS = 10000;
const CUSTOMERS = 20000;
const WORDS = ['apple', 'samsung pro', 'xiaomi', 'google max', 'sony', 'nokia lite', 'ultra', 'mini'];

const visits = (rate, duration, startTime = '0s') => ({
  executor: 'constant-arrival-rate', rate, timeUnit: '1s', duration, startTime,
  preAllocatedVUs: rate * 10, maxVUs: rate * 60,
});

const STEPS = [5, 10, 15, 20]; // visits per second
const PROFILES = {
  // Does everything still answer?
  smoke: { visits: visits(1, '10s') },
  // A busy hour, in short. This one must meet the objectives.
  load: { visits: visits(Number(__ENV.RATE) || 5, '60s') },
  // How much is too much? Each step is a scenario, with a line of its own in the result.
  stress: Object.fromEntries(STEPS.map((rate, i) => [`rate_${String(rate).padStart(2, '0')}`,
    visits(rate, '15s', `${i * 20}s`)])),
};
const scenarios = PROFILES[__ENV.PROFILE];

const ENDPOINTS = [
  'GET /products', 'GET /products/search', 'GET /products/suggestions', 'GET /products/:id',
  'POST /auth/login', 'GET /categories/tree', 'GET /products/:id/reviews', 'GET /products/:id/variants',
  'GET /carts', 'POST /carts/:id/items', 'GET /users/addresses', 'GET /shipping/methods', 'POST /checkout/preview',
  'POST /checkout', 'GET /payments/methods', 'POST /payments', 'GET /orders', 'GET /orders/:id',
];
// The objectives of docs/operations.md, for each endpoint alone too. Checking a password is slow on purpose.
const FAST = ['p(95)<300'];
const SIGN_IN = ['p(95)<500'];
const limits = (tag, names) => Object.fromEntries(names.map((name) => [
  `http_req_duration{${tag}:${name}}`, name === 'POST /auth/login' ? SIGN_IN : FAST,
]));

export const options = {
  scenarios,
  summaryTrendStats: ['count', 'med', 'p(95)', 'max'],
  thresholds: {
    checks: ['rate>0.999'],
    ...(__ENV.PROFILE === 'stress'
      ? limits('scenario', Object.keys(scenarios))
      : { http_req_duration: FAST, ...limits('name', ENDPOINTS) }),
  },
};

const pick = (list) => list[Math.floor(Math.random() * list.length)];
// Some products are looked at much more often than others.
const popularProduct = () => 1 + Math.floor(PRODUCTS * Math.random() ** 3);
const think = () => sleep(0.5 + Math.random());

export default function () {
  const visit = exec.scenario.iterationInTest;
  // An address for each visitor, or the rate limits would take them all for one. 198.18.0.0/15 is for load tests.
  const headers = {
    'Content-Type': 'application/json',
    'Idempotency-Key': `visit-${exec.scenario.name}-${visit}`,
    'X-Forwarded-For': `198.${18 + (visit >> 16) % 2}.${(visit >> 8) % 256}.${visit % 256}`,
  };

  function call(method, name, path, body) {
    const response = http.request(method, API + path, body && JSON.stringify(body),
      { headers, tags: { name: `${method} ${name}` } });
    const ok = check(response, { 'answers 2xx': (r) => r.status >= 200 && r.status < 300 });
    if (!ok) console.error(`${method} ${path}: ${response.status} ${String(response.body).slice(0, 300)}`);
    return ok ? response.json('data') : {};
  }
  const get = (name, path = name) => call('GET', name, path);
  const post = (name, body, path = name) => call('POST', name, path, body);

  lookAround(get);
  if (visit % 10 !== 9) return;

  const login = { email: `customer${1 + visit % CUSTOMERS}@example.com`, password: 'password' };
  headers.Authorization = `Bearer ${post('/auth/login', login).token}`;
  order(get, post);
}

function lookAround(get) {
  get('/products', `/products?page=${1 + Math.floor(Math.random() * 5)}`);
  think();
  const words = pick(WORDS);
  [2, 3, 5].forEach((typed) => {
    get('/products/suggestions', `/products/suggestions?search=${encodeURIComponent(words.slice(0, typed))}`);
    sleep(0.2);
  });
  get('/products/search', `/products/search?facets=true&search=${encodeURIComponent(words)}`);
  think();
  for (let i = 0; i < 2; i++) {
    get('/products/:id', `/products/product-${popularProduct()}`);
    think();
  }
}

function order(get, post) {
  get('/categories/tree');
  const product = popularProduct();
  get('/products/:id', `/products/${product}`);
  get('/products/:id/reviews', `/products/${product}/reviews`);
  const variant = get('/products/:id/variants', `/products/${product}/variants`)[0];
  think();

  const cart = get('/carts').cart?.id;
  post('/carts/:id/items', { cart_item: { product_id: product, product_variant_id: variant?.id, quantity: 1 } },
    `/carts/${cart}/items`);
  think();

  const checkout = {
    cart_id: cart,
    shipping_address_id: get('/users/addresses').addresses?.[0].id,
    shipping_method_id: get('/shipping/methods')[0]?.id,
  };
  post('/checkout/preview', checkout);
  think();
  const placed = post('/checkout', checkout).order?.id;
  const method = get('/payments/methods').payment_methods?.[0].id;
  post('/payments', { order_id: placed, payment: { payment_method_id: method } });
  get('/orders');
  get('/orders/:id', `/orders/${placed}`);
}

// One line for each endpoint, or each step of the stress test. k6 marks what misses an objective with its exit code.
export function handleSummary({ metrics }) {
  const line = (name, values, missed) => [
    name.padEnd(30), String(values.count).padStart(8),
    ...['med', 'p(95)', 'max'].map((stat) => `${Math.round(values[stat])} ms`.padStart(10)),
    missed ? '  too slow' : '',
  ].join('');
  const missed = (metric) => Object.values(metric.thresholds || {}).some(({ ok }) => !ok);

  const rows = __ENV.PROFILE === 'stress'
    ? Object.keys(scenarios).map((name) => [name.replace('rate_', 'Visits per second: '), `{scenario:${name}}`])
    : [...ENDPOINTS.map((name) => [name, `{name:${name}}`]), ['All requests', '']];
  const lines = rows.map(([name, tag]) => [name, metrics[`http_req_duration${tag}`]])
    .filter(([, metric]) => metric?.values.count)
    .map(([name, metric]) => line(name, metric.values, missed(metric)));
  const { passes, fails } = metrics.checks.values;

  return {
    stdout: [
      '', `${'Endpoint'.padEnd(30)}Requests    Median       p95       Max`, ...lines, '',
      `${metrics.http_reqs.values.rate.toFixed(1)} requests per second. ${fails} of ${passes + fails} failed.`, '',
    ].join('\n'),
  };
}
