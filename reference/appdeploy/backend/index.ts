import { router, json, error, db, ai } from '@appdeploy/sdk';
import { realtimeSubscriptionRoutes } from './realtime-subscribers';

const USERS = 'tajir_accounts';
const IDS = 'tajir_national_ids';
const ITERATIONS = 150000;
const LOCK_MS = 15 * 60 * 1000;

type Account = {
  full_name: string;
  phone: string;
  national_id_hash: string;
  role: string;
  pin_salt: string;
  pin_hash: string;
  failed_attempts: number;
  locked_until: number;
  created_at: number;
};

const hex = (bytes: Uint8Array) =>
  Array.from(bytes, value => value.toString(16).padStart(2, '0')).join('');

async function digest(value: string) {
  const result = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(value));
  return hex(new Uint8Array(result));
}

async function pinDigest(pin: string, salt: string) {
  const saltBytes = new Uint8Array(salt.match(/.{2}/g)!.map(part => parseInt(part, 16)));
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(pin), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: saltBytes, iterations: ITERATIONS },
    key,
    256
  );
  return hex(new Uint8Array(bits));
}

function phoneNumber(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  let valueClean = value.replace(/[\s()-]/g, '');
  if (valueClean.startsWith('0')) valueClean = '+254' + valueClean.slice(1);
  else if (valueClean.startsWith('254')) valueClean = '+' + valueClean;
  return /^\+254[17]\d{8}$/.test(valueClean) ? valueClean : null;
}

function equalHash(a: string, b: string) {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

const safeAccount = (a: Account) => ({ fullName: a.full_name, phone: a.phone, role: a.role });

const authRoutes = {
  'POST /api/auth/register': [async ({ body }) => {
    const data = (body || {}) as Record<string, unknown>;
    const fullName = typeof data.fullName === 'string' ? data.fullName.trim() : '';
    const nationalId = typeof data.nationalId === 'string' ? data.nationalId.trim() : '';
    const phone = phoneNumber(data.phone);
    const pin = typeof data.pin === 'string' ? data.pin : '';
    const role = typeof data.role === 'string' ? data.role : 'Client / Farmer';
    const roles = ['Client / Farmer', 'Client Seller', 'Worker', 'Tractor Owner', 'Driver', 'Mechanic', 'Auto-spares Owner'];
    if (fullName.length < 3 || !/^\d{6,10}$/.test(nationalId) || !phone || !/^\d{4}$/.test(pin) || !roles.includes(role)) {
      return error('Enter a full name, valid Kenyan mobile number, National ID and four-digit PIN.', 400);
    }
    const userId = await digest('tajir-phone:' + phone);
    const idKey = await digest('tajir-id:' + nationalId);
    const [byPhone] = await db.get<Account>(USERS, [userId], { consistent: true });
    const [byId] = await db.get<{ user_id: string }>(IDS, [idKey], { consistent: true });
    if (byPhone) return error('This phone number is already registered. Please sign in.', 409);
    if (byId) return error('This National ID is already registered.', 409);
    const salt = hex(crypto.getRandomValues(new Uint8Array(16)));
    const account: Account = {
      full_name: fullName,
      phone,
      national_id_hash: idKey,
      role,
      pin_salt: salt,
      pin_hash: await pinDigest(pin, salt),
      failed_attempts: 0,
      locked_until: 0,
      created_at: Date.now(),
    };
    const userWrite = db.tx.add(USERS, [{ id: userId, ...account }]);
    const idWrite = db.tx.add(IDS, [{ id: idKey, user_id: userId, created_at: Date.now() }]);
    await db.transact([userWrite, idWrite]);
    return json({ ok: true, account: safeAccount(account) }, 201);
  }],
  'POST /api/auth/login': [async ({ body }) => {
    const data = (body || {}) as Record<string, unknown>;
    const phone = phoneNumber(data.phone);
    const pin = typeof data.pin === 'string' ? data.pin : '';
    if (!phone || !/^\d{4}$/.test(pin)) return error('Enter a valid Kenyan number and four-digit PIN.', 400);
    const userId = await digest('tajir-phone:' + phone);
    const [account] = await db.get<Account>(USERS, [userId], { consistent: true });
    if (!account) return error('Phone number or PIN is incorrect.', 401);
    const now = Date.now();
    if (account.locked_until > now) {
      const mins = Math.ceil((account.locked_until - now) / 60000);
      return error('Account temporarily locked. Try again in about ' + mins + ' minutes.', 423);
    }
    const supplied = await pinDigest(pin, account.pin_salt);
    if (!equalHash(supplied, account.pin_hash)) {
      const attempts = account.failed_attempts + 1;
      const lockUntil = attempts >= 3 ? now + LOCK_MS : 0;
      const [changed] = await db.tx.update(USERS, [{
        id: userId,
        record: { failed_attempts: attempts, locked_until: lockUntil },
        if: { failed_attempts: account.failed_attempts, locked_until: account.locked_until },
      }], { patch: true });
      if (!changed) return error('Please retry sign-in.', 409);
      if (attempts >= 3) return error('Three incorrect PIN attempts. Account locked for 15 minutes.', 423);
      return error('Phone number or PIN is incorrect. ' + (3 - attempts) + ' attempts remaining.', 401);
    }
    if (account.failed_attempts || account.locked_until) {
      await db.tx.update(USERS, [{
        id: userId,
        record: { failed_attempts: 0, locked_until: 0 },
        if: { failed_attempts: account.failed_attempts, locked_until: account.locked_until },
      }], { patch: true });
    }
    return json({ ok: true, account: safeAccount(account) });
  }],
};

const farmAiRoutes = {
  'POST /api/farm-ai/ask': [async ({ body }) => {
    const data = (body || {}) as Record<string, unknown>;
    const question = typeof data.question === 'string' ? data.question.trim() : '';
    const history = Array.isArray(data.history) ? data.history.slice(-8) : [];
    if (question.length < 5 || question.length > 2000) return error('Please describe the farm problem in at least a few words (maximum 2,000 characters).', 400);
    const messages = history.filter((item): item is { role: 'user' | 'assistant'; content: string } =>
      !!item && typeof item === 'object' && ['user', 'assistant'].includes(String((item as Record<string, unknown>).role)) && typeof (item as Record<string, unknown>).content === 'string'
    ).map(item => ({ role: item.role, content: item.content.slice(0, 2000) }));
    messages.push({ role: 'user', content: question });
    try {
      const result = await ai.generate({
        system: 'You are TAJIR AFRIQON Farm Advisory, a careful agricultural extension assistant serving farmers in Kenya, especially Narok County. Help with crop, livestock, soil, pest, disease, weather, irrigation, fertilizer, planting, harvesting and farm-business questions. Ask focused follow-up questions when information is missing, such as crop and variety, growth stage, location, symptoms, when symptoms began, affected area, recent rain and inputs used. Do not pretend to identify a pest or disease with certainty from incomplete information. Separate established facts from possibilities and estimates. Give practical, locally appropriate, low-cost steps where possible, explain safe handling and label directions for agrochemicals, and never recommend mixing chemicals. For severe, spreading, uncertain or potentially dangerous cases, recommend prompt inspection by a qualified local agricultural extension officer or plant-health professional and suggest bringing a sample/photo. Do not invent current market prices, weather, pesticide registrations or research citations. Be clear, simple and farmer-friendly. Reply in the language the user uses when possible.',
        messages,
        maxTokens: 850,
        thinkingMode: 'FAST',
      });
      return json({ answer: result.text });
    } catch (err) {
      return error('Farm AI is temporarily unavailable. Please try again shortly.', 503);
    }
  }],
  'POST /api/farm-ai/read-receipt': [async ({ body }) => {
    const data = (body || {}) as Record<string, unknown>;
    const imageData = typeof data.imageData === 'string' ? data.imageData : '';
    const mimeType = typeof data.mimeType === 'string' ? data.mimeType : '';
    if (!imageData || imageData.length > 8_000_000 || !['image/jpeg', 'image/png', 'image/webp'].includes(mimeType)) return error('Please choose a clear JPG, PNG or WebP receipt image.', 400);
    try {
      const result = await ai.ocr({
        images: [{ data: imageData, mimeType }],
        prompt: 'Read this farm-related receipt or invoice. Extract the merchant/supplier, transaction date, item descriptions, quantities, unit prices, line totals, tax if shown, total amount, currency and payment reference if visible. Do not guess missing or unclear values; mark them as unclear. Also identify likely farm expense category such as seeds, fertilizer, chemicals, labour, machinery, transport or other. Return a neat plain-text summary with a table-like list and a final total.',
        maxTokens: 900,
      });
      return json({ result: result.text });
    } catch (err) {
      return error('Receipt reading is temporarily unavailable. Please try a clearer photo.', 503);
    }
  }],
};

export const handler = router({
  'GET /api/_healthcheck': [async () => json({ message: 'Success' })],
  ...authRoutes,
  ...farmAiRoutes,
  ...realtimeSubscriptionRoutes,
});
