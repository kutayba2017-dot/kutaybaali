import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

// CREVA deposit payments through Wayl.
// - POST Bearer <user JWT>, {action:"pay"|"check"|"cancel", booking_id}
// - POST with x-wayl-signature-256 -> webhook from Wayl
// Secrets: WAYL_TOKEN or WAYL_API_KEY (merchant token, set in the Supabase dashboard, never in the site).
// Mode: settings.wayl_mode = off | test (admins only) | live.
// Deploy with JWT verification off: Wayl's webhook carries no JWT; users are checked here.

const env = (k: string) => Deno.env.get(k) || "";
const sb = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });
const TOKEN = env("WAYL_TOKEN") || env("WAYL_API_KEY");
const API = env("WAYL_API") || "https://api.thewayl.com";
const HOOK = env("SUPABASE_URL") + "/functions/v1/wayl";
const BACK = "https://crevaiq.com/#/bookings";
const ORIGINS = ["https://crevaiq.com", "https://www.crevaiq.com"];
const PAID = ["Complete", "Delivered"];
const DEAD = ["Cancelled", "Rejected", "Returned", "Failed"];
const LINK_MINUTES = 60;

type Payment = {
  id: string; booking_id: string | null; reference_id: string; env: string; amount: number;
  webhook_secret: string; url: string | null; status: string; created_at: string; paid_at: string | null;
};

function cors(req: Request) {
  const o = req.headers.get("origin") || "";
  return {
    "Access-Control-Allow-Origin": ORIGINS.includes(o) ? o : ORIGINS[0],
    "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}
const json = (req: Request, body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors(req), "Content-Type": "application/json" } });

const hex = (b: Uint8Array) => Array.from(b, (x) => x.toString(16).padStart(2, "0")).join("");
const random = (n: number) => hex(crypto.getRandomValues(new Uint8Array(n)));

async function signed(body: Uint8Array, signature: string, secret: string) {
  if (!/^[0-9a-f]{64}$/i.test(signature)) return false;
  const key = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  const sig = new Uint8Array(signature.match(/../g)!.map((h) => parseInt(h, 16)));
  return crypto.subtle.verify("HMAC", key, sig, body);
}

async function wayl(path: string, body?: unknown) {
  const r = await fetch(API + path, {
    method: body === undefined ? "GET" : "POST",
    headers: { "X-WAYL-AUTHENTICATION": TOKEN, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
    signal: AbortSignal.timeout(15000),
  });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`wayl ${r.status} ${j?.message || ""}`);
  return j.data;
}

// Asks Wayl for the real state of a link and applies it. The webhook body is never trusted.
async function sync(p: Payment): Promise<string> {
  if (p.paid_at) return "paid";
  const d = await wayl(`/api/v1/links/${encodeURIComponent(p.reference_id)}`);
  const status = String(d?.status || "");
  if (!PAID.includes(status)) {
    if (status && status !== p.status) await sb.from("payments").update({ status }).eq("id", p.id);
    return status;
  }
  // claim the payment first, so the webhook and the return page cannot both apply it
  const { data: claim, error } = await sb.from("payments")
    .update({ status, paid_at: new Date().toISOString() }).eq("id", p.id).is("paid_at", null).select("id");
  if (error) throw error;
  if (!claim?.length) return "paid";

  let applied = false;
  if (p.booking_id && Number(d.total) === p.amount) {
    const r = await sb.from("bookings").update({ status: "paid" })
      .eq("id", p.booking_id).eq("status", "pending").eq("deposit", p.amount).select("id");
    if (r.error) {
      await sb.from("payments").update({ paid_at: null }).eq("id", p.id);
      throw r.error;
    }
    applied = !!r.data?.length;
  }
  // money arrived but no booking took it (cancelled, deleted, paid twice): the admin must refund or fix
  if (!applied) await sb.from("payments").update({ needs_review: true }).eq("id", p.id);
  return "paid";
}

async function openPayments(bookingId: string) {
  const { data, error } = await sb.from("payments").select("*")
    .eq("booking_id", bookingId).is("paid_at", null).order("created_at", { ascending: false });
  if (error) throw error;
  return ((data || []) as Payment[]).filter((p) => !DEAD.includes(p.status));
}

async function webhook(req: Request, signature: string) {
  const raw = new Uint8Array(await req.arrayBuffer());
  if (raw.length > 20000) return json(req, { error: "too large" }, 413);
  let ref = "";
  try { ref = String(JSON.parse(new TextDecoder().decode(raw)).referenceId || ""); } catch { /* not JSON */ }
  const { data: p } = await sb.from("payments").select("*").eq("reference_id", ref).maybeSingle();
  if (!p || !(await signed(raw, signature, p.webhook_secret))) return json(req, { error: "not allowed" }, 401);
  await sync(p as Payment); // an error here returns 500, so Wayl tries again
  return json(req, { ok: true });
}

async function user(req: Request) {
  const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
  const { data } = await sb.auth.getUser(token);
  if (!data?.user) return null;
  const a = await sb.from("admins").select("user_id").eq("user_id", data.user.id).maybeSingle();
  return { id: data.user.id, admin: !!a.data };
}

async function handle(req: Request) {
  const signature = req.headers.get("x-wayl-signature-256");
  if (signature !== null) return webhook(req, signature);

  const u = await user(req);
  if (!u) return json(req, { error: "login" }, 401);
  const { action, booking_id } = await req.json().catch(() => ({}));
  if (!["pay", "check", "cancel"].includes(action) || !/^[0-9a-f-]{36}$/i.test(booking_id || "")) {
    return json(req, { error: "bad request" }, 400);
  }
  const { data: b } = await sb.from("bookings")
    .select("id,client_id,status,pro_response,deposit").eq("id", booking_id).maybeSingle();
  if (!b || (b.client_id !== u.id && !u.admin)) return json(req, { error: "not allowed" }, 403);

  if (action === "check" || action === "cancel") {
    let paid = b.status !== "pending" && b.status !== "cancelled";
    for (const p of await openPayments(b.id)) {
      if ((await sync(p)) === "paid") paid = true;
      else if (action === "cancel") {
        await wayl(`/api/v1/links/${encodeURIComponent(p.reference_id)}/invalidate-if-pending`, {});
        await sb.from("payments").update({ status: "Cancelled" }).eq("id", p.id);
      }
    }
    return json(req, { paid });
  }

  const s = await sb.from("settings").select("value").eq("key", "wayl_mode").maybeSingle();
  const mode = s.data?.value;
  if (!TOKEN || !(mode === "live" || (mode === "test" && u.admin))) {
    return json(req, { error: "off" }, 403);
  }
  if (b.client_id !== u.id) return json(req, { error: "not allowed" }, 403);
  if (b.status !== "pending" || b.pro_response !== "accepted" || !(b.deposit >= 1000)) {
    return json(req, { error: "not payable" }, 409);
  }

  // one live link per booking: reuse it, and settle it if it was already paid
  for (const p of await openPayments(b.id)) {
    const status = await sync(p);
    if (status === "paid") return json(req, { paid: true });
    const fresh = Date.now() - Date.parse(p.created_at) < (LINK_MINUTES - 5) * 60000;
    if (fresh && status === "Created" && p.url && p.env === mode && p.amount === b.deposit) {
      return json(req, { url: p.url });
    }
    await wayl(`/api/v1/links/${encodeURIComponent(p.reference_id)}/invalidate-if-pending`, {});
    await sb.from("payments").update({ status: "Cancelled" }).eq("id", p.id);
  }

  const code = b.id.slice(0, 8).toUpperCase();
  const row = {
    booking_id: b.id, user_id: u.id, env: mode, amount: b.deposit,
    reference_id: `crv-${code}-${random(8)}`, webhook_secret: random(32),
  };
  const ins = await sb.from("payments").insert(row).select("id").single();
  if (ins.error) throw ins.error;
  try {
    const link = await wayl("/api/v1/links", {
      env: mode, referenceId: row.reference_id, total: b.deposit, currency: "IQD",
      customParameter: b.id,
      lineItem: [{ label: `عربون حجز CREVA رقم ${code}`, amount: b.deposit, type: "increase" }],
      webhookUrl: HOOK, webhookSecret: row.webhook_secret,
      redirectionUrl: BACK, linkExpiresIn: LINK_MINUTES + "m",
    });
    if (!link?.url) throw new Error("wayl: no url");
    await sb.from("payments").update({ url: link.url }).eq("id", ins.data.id);
    return json(req, { url: link.url });
  } catch (e) {
    await sb.from("payments").update({ status: "Failed" }).eq("id", ins.data.id);
    throw e;
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return json(req, { error: "method" }, 405);
  try {
    return await handle(req);
  } catch (e) {
    console.error(e);
    return json(req, { error: "failed" }, 502);
  }
});
