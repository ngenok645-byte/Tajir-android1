import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...cors, "Content-Type": "application/json" },
});
const env = (name: string) => Deno.env.get(name) ?? "";
const required = [
  "SUPABASE_URL", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_ANON_KEY",
  "DARAJA_CONSUMER_KEY", "DARAJA_CONSUMER_SECRET",
  "DARAJA_SHORTCODE", "DARAJA_PASSKEY", "DARAJA_CALLBACK_URL",
];
const missing = () => required.filter((name) => !env(name));
const cleanPhone = (value: unknown) => {
  let digits = String(value ?? "").replace(/\D/g, "");
  if (digits.startsWith("0") && digits.length === 10) digits = "254" + digits.slice(1);
  if (digits.startsWith("7") && digits.length === 9) digits = "254" + digits;
  if (!/^254[17]\d{8}$/.test(digits)) throw new Error("Enter a valid Safaricom M-Pesa number.");
  return digits;
};
const darajaBase = () => env("DARAJA_ENV") === "production"
  ? "https://api.safaricom.co.ke" : "https://sandbox.safaricom.co.ke";

async function accessToken() {
  const credentials = btoa(env("DARAJA_CONSUMER_KEY") + ":" + env("DARAJA_CONSUMER_SECRET"));
  const response = await fetch(darajaBase() + "/oauth/v1/generate?grant_type=client_credentials", {
    headers: { Authorization: "Basic " + credentials },
    signal: AbortSignal.timeout(12000),
  });
  const data = await response.json();
  if (!response.ok || !data.access_token) throw new Error("M-Pesa service could not authenticate.");
  return String(data.access_token);
}

function timestamp() {
  const d = new Date();
  const p = (n: number) => String(n).padStart(2, "0");
  return d.getFullYear() + p(d.getMonth()+1) + p(d.getDate()) + p(d.getHours()) + p(d.getMinutes()) + p(d.getSeconds());
}
function stkPassword(ts: string) {
  return btoa(env("DARAJA_SHORTCODE") + env("DARAJA_PASSKEY") + ts);
}

async function verifyStk(checkoutId: string) {
  const token = await accessToken();
  const ts = timestamp();
  const response = await fetch(darajaBase() + "/mpesa/stkpushquery/v1/query", {
    method: "POST",
    headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
    body: JSON.stringify({
      BusinessShortCode: env("DARAJA_SHORTCODE"),
      Password: stkPassword(ts),
      Timestamp: ts,
      CheckoutRequestID: checkoutId,
    }),
    signal: AbortSignal.timeout(12000),
  });
  const data = await response.json();
  return { ok: response.ok && String(data.ResultCode ?? "") === "0", data };
}

function callbackMeta(callback: any, key: string) {
  const items = callback?.Body?.stkCallback?.CallbackMetadata?.Item;
  if (!Array.isArray(items)) return null;
  return items.find((item: any) => item.Name === key)?.Value ?? null;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ success: false, error: "Method not allowed." }, 405);

  const supabaseUrl = env("SUPABASE_URL");
  const serviceKey = env("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !serviceKey) return json({ success: false, error: "Payment service is not configured." }, 503);
  const admin = createClient(supabaseUrl, serviceKey, { auth: { persistSession: false } });

  const url = new URL(req.url);
  if (url.searchParams.get("action") === "callback") {
    try {
      const payload = await req.json();
      const callback = payload?.Body?.stkCallback;
      const checkoutId = String(callback?.CheckoutRequestID ?? "");
      if (!checkoutId) return json({ ResultCode: 0, ResultDesc: "Accepted" });
      const payment = await admin.from("tajir_academy_payments")
        .select("id,user_id,lesson_id,amount_kes,status,phone,merchant_request_id")
        .eq("checkout_request_id", checkoutId).maybeSingle();
      if (payment.error || !payment.data || payment.data.status !== "pending") {
        return json({ ResultCode: 0, ResultDesc: "Accepted" });
      }
      if (String(callback?.ResultCode ?? "") !== "0") {
        await admin.from("tajir_academy_payments").update({
          status: "failed", result_code: String(callback?.ResultCode ?? "failed"),
        }).eq("id", payment.data.id);
        return json({ ResultCode: 0, ResultDesc: "Accepted" });
      }
      const verified = await verifyStk(checkoutId);
      const amount = Number(callbackMeta(payload, "Amount") ?? 0);
      const receipt = String(callbackMeta(payload, "MpesaReceiptNumber") ?? "");
      const phone = String(callbackMeta(payload, "PhoneNumber") ?? "");
      if (!verified.ok || amount !== Number(payment.data.amount_kes) || amount !== 30 ||
          !receipt || !phone ||
          phone !== String(payment.data.phone).replace(/\\D/g, "") ||
          String(callback?.MerchantRequestID ?? "") !== String(payment.data.merchant_request_id ?? "")) {
        return json({ ResultCode: 0, ResultDesc: "Accepted" });
      }
      const updated = await admin.from("tajir_academy_payments").update({
        status: "verified", mpesa_receipt: receipt, result_code: "0", verified_at: new Date().toISOString(),
      }).eq("id", payment.data.id).eq("status", "pending").select("id").maybeSingle();
      if (updated.data) {
        await admin.from("tajir_academy_unlocks").upsert({
          user_id: payment.data.user_id,
          lesson_id: payment.data.lesson_id,
          payment_id: payment.data.id,
        }, { onConflict: "user_id,lesson_id", ignoreDuplicates: true });
      }
      return json({ ResultCode: 0, ResultDesc: "Accepted" });
    } catch (_error) {
      return json({ ResultCode: 0, ResultDesc: "Accepted" });
    }
  }

  const missingNames = missing();
  if (missingNames.length) return json({
    success: false,
    error: "M-Pesa is not yet configured. TAJIR must add its Daraja credentials and callback URL before taking payments.",
  }, 503);

  const authHeader = req.headers.get("Authorization") ?? "";
  const bearer = authHeader.replace(/^Bearer\s+/i, "");
  if (!bearer) return json({ success: false, error: "Sign in to your TAJIR account first." }, 401);
  const userClient = createClient(supabaseUrl, env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: "Bearer " + bearer } },
    auth: { persistSession: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(bearer);
  if (userError || !userData.user) return json({ success: false, error: "Your session has expired. Sign in again." }, 401);

  try {
    const body = await req.json();
    if (body.action !== "initiate") return json({ success: false, error: "Unsupported payment action." }, 400);
    const lessonId = Number(body.lesson_id);
    if (!Number.isInteger(lessonId) || lessonId < 3 || lessonId > 20) {
      return json({ success: false, error: "Choose a paid lesson between 3 and 20." }, 400);
    }
    const phone = cleanPhone(body.phone);
    const token = await accessToken();
    const ts = timestamp();
    const response = await fetch(darajaBase() + "/mpesa/stkpush/v1/processrequest", {
      method: "POST",
      headers: { Authorization: "Bearer " + token, "Content-Type": "application/json" },
      body: JSON.stringify({
        BusinessShortCode: env("DARAJA_SHORTCODE"),
        Password: stkPassword(ts),
        Timestamp: ts,
        TransactionType: "CustomerPayBillOnline",
        Amount: 30,
        PartyA: phone,
        PartyB: env("DARAJA_SHORTCODE"),
        PhoneNumber: phone,
        CallBackURL: env("DARAJA_CALLBACK_URL"),
        AccountReference: "TAJIR-ACADEMY-L" + lessonId,
        TransactionDesc: "TAJIR Farm Academy lesson " + lessonId,
      }),
      signal: AbortSignal.timeout(15000),
    });
    const data = await response.json();
    if (!response.ok || data.ResponseCode !== "0" || !data.CheckoutRequestID) {
      return json({ success: false, error: "M-Pesa could not start the payment. Check the number and try again." }, 502);
    }
    const saved = await admin.from("tajir_academy_payments").insert({
      user_id: userData.user.id, lesson_id: lessonId, amount_kes: 30, phone,
      merchant_request_id: String(data.MerchantRequestID ?? ""),
      checkout_request_id: String(data.CheckoutRequestID),
      status: "pending",
    });
    if (saved.error) return json({ success: false, error: "The payment request could not be recorded. Contact TAJIR support before retrying." }, 500);
    return json({ success: true, status: "pending", message: "Check your phone and complete the M-Pesa prompt." });
  } catch (error) {
    return json({ success: false, error: error instanceof Error ? error.message : "Payment could not be started." }, 400);
  }
});
