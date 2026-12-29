import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

// Web Push sender for CREVA.
// - GET  ?pk            -> public VAPID key (safe to expose)
// - POST x-hook-secret  -> event from a database trigger / scan function
// - POST Bearer <admin JWT>, {event:"test"} -> sends a test notification to that admin

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const ORIGINS = ["https://crevaiq.com", "https://www.crevaiq.com"];

function cors(req: Request) {
  const o = req.headers.get("origin") || "";
  return {
    "Access-Control-Allow-Origin": ORIGINS.includes(o) ? o : ORIGINS[0],
    "Access-Control-Allow-Headers": "authorization, content-type, x-hook-secret, apikey",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Vary": "Origin",
  };
}
const json = (req: Request, body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors(req), "Content-Type": "application/json" } });

async function readCfg() {
  const { data } = await sb.from("internal_config").select("key,value");
  const m: Record<string, string> = {};
  (data || []).forEach((r: { key: string; value: string }) => (m[r.key] = r.value));
  return m;
}

async function getCfg() {
  let m = await readCfg();
  if (!m.vapid_public || !m.vapid_private) {
    const k = webpush.generateVAPIDKeys();
    await sb.from("internal_config").upsert(
      [{ key: "vapid_public", value: k.publicKey }, { key: "vapid_private", value: k.privateKey }],
      { onConflict: "key", ignoreDuplicates: true },
    );
    m = await readCfg();
  }
  return m;
}

function safeEq(a: string, b: string) {
  if (!a || !b || a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

const money = (n: number) => Number(n || 0).toLocaleString("en-US");

async function adminIds(): Promise<string[]> {
  const { data } = await sb.from("admins").select("user_id");
  return (data || []).map((r: { user_id: string }) => r.user_id);
}

type Msg = { users: string[]; title: string; body: string; url: string; tag: string };

async function build(event: string, d: Record<string, string>): Promise<Msg[]> {
  if (event === "signup") {
    return [{ users: await adminIds(), title: "👤 تسجيل جديد", body: "سجّل مستخدم جديد في CREVA", url: "/admin.html#users", tag: "signup" }];
  }
  if (event === "work_flagged") {
    return [{ users: await adminIds(), title: "🚫 صورة مرفوضة آلياً", body: "تم حذف صورة غير لائقة رفعها أحد المشتركين", url: "/admin.html#works", tag: "work_flagged" }];
  }
  if (event === "new_pro") {
    const { data: p } = await sb.from("pros").select("name,category").eq("id", d.pro_id).maybeSingle();
    if (!p) return [];
    return [{ users: await adminIds(), title: "🎬 مشترك جديد", body: `${p.name} — ${p.category}`, url: "/admin.html#pros", tag: "new_pro" }];
  }
  if (event === "new_booking") {
    const { data: b } = await sb.from("bookings").select("project,fee,date,pro_id").eq("id", d.booking_id).maybeSingle();
    if (!b) return [];
    const { data: p } = await sb.from("pros").select("user_id").eq("id", b.pro_id).maybeSingle();
    const out: Msg[] = [{ users: await adminIds(), title: "🔔 حجز جديد", body: `${b.project} — ${money(b.fee)} د.ع`, url: "/admin.html#bk", tag: "booking" }];
    if (p?.user_id) out.push({ users: [p.user_id], title: "🔔 طلب حجز جديد", body: `${b.project}${b.date ? " بتاريخ " + b.date : ""}. افتح حجوزاتي للقبول أو الاعتذار`, url: "/#/bookings", tag: "booking" });
    return out;
  }
  if (event === "paid") {
    const { data: b } = await sb.from("bookings").select("project,client_id,pro_id").eq("id", d.booking_id).maybeSingle();
    if (!b) return [];
    const { data: p } = await sb.from("pros").select("user_id").eq("id", b.pro_id).maybeSingle();
    const out: Msg[] = [{ users: [b.client_id], title: "✅ تم تأكيد العربون", body: `حجزك (${b.project}) مؤكد. يمكنك الآن التواصل مع المشترك من صفحة حجوزاتي`, url: "/#/bookings", tag: "paid" }];
    if (p?.user_id) out.push({ users: [p.user_id], title: "✅ حجز مؤكد", body: `تم تأكيد العربون لحجز (${b.project}). تواصل مع الزبون من حجوزاتي`, url: "/#/bookings", tag: "paid" });
    return out;
  }
  if (event === "booking_accepted" || event === "booking_declined") {
    const { data: b } = await sb.from("bookings").select("project,date,client_id").eq("id", d.booking_id).maybeSingle();
    if (!b) return [];
    const ok = event === "booking_accepted";
    return [
      { users: [b.client_id], title: ok ? "✅ وافق المحترف" : "❌ اعتذر المحترف", body: ok ? "ادفع العربون لتثبيت حجزك، التفاصيل في حجوزاتي" : "لم تدفع شيئاً. يمكنك اختيار محترف آخر", url: "/#/bookings", tag: "answer" },
      { users: await adminIds(), title: ok ? "✅ المحترف وافق، انتظر العربون" : "❌ المحترف اعتذر عن حجز", body: `${b.project}${b.date ? " - " + b.date : ""}`, url: "/admin.html#bk", tag: "answer" },
    ];
  }
  if (event === "new_quote" || event === "quoted") {
    const { data: q } = await sb.from("quotes").select("client_id,price,gov").eq("id", d.id).maybeSingle();
    if (!q) return [];
    if (event === "new_quote") return [{ users: await adminIds(), title: "💬 طلب عرض سعر", body: `طلب جديد بانتظار تسعيرك (${q.gov})`, url: "/admin.html#quo", tag: "quote" }];
    return [{ users: [q.client_id], title: "💬 وصلك عرض السعر", body: `السعر: ${money(q.price)} د.ع. افتح حجوزاتي للموافقة`, url: "/#/bookings", tag: "quote" }];
  }
  if (event === "new_job") {
    const { data: j } = await sb.from("jobs").select("title").eq("id", d.id).maybeSingle();
    if (!j) return [];
    return [{ users: await adminIds(), title: "📢 فرصة عمل بانتظار المراجعة", body: j.title, url: "/admin.html#jobs", tag: "job" }];
  }
  if (event === "ops_admin" || event === "ops_user") {
    // sent by the ops monitor function (hook secret only); text is clipped, links stay on the site
    const clip = (s: unknown, k: number) => String(s || "").slice(0, k);
    const url = clip(d.url || "/admin.html", 120);
    if (!url.startsWith("/")) return [];
    const users = event === "ops_admin" ? await adminIds() : (d.user_id ? [d.user_id] : []);
    return [{ users, title: clip(d.title, 80), body: clip(d.body, 220), url, tag: clip(d.tag || "ops", 30) }];
  }
  if (event === "new_application") {
    const { data: a } = await sb.from("applications").select("job_id").eq("id", d.id).maybeSingle();
    if (!a) return [];
    const { data: j } = await sb.from("jobs").select("title").eq("id", a.job_id).maybeSingle();
    return [{ users: await adminIds(), title: "🙋 متقدم جديد", body: j?.title || "فرصة عمل", url: "/admin.html#apps", tag: "application" }];
  }
  return [];
}

async function deliver(msgs: Msg[], cfg: Record<string, string>) {
  webpush.setVapidDetails("https://crevaiq.com", cfg.vapid_public, cfg.vapid_private);
  let sent = 0, dead = 0;
  for (const m of msgs) {
    const users = [...new Set(m.users.filter(Boolean))];
    if (!users.length) continue;
    const { data: subs } = await sb.from("push_subs").select("endpoint,p256dh,auth").in("user_id", users);
    const payload = JSON.stringify({ title: m.title, body: m.body, url: m.url, tag: m.tag });
    await Promise.allSettled((subs || []).map(async (s: { endpoint: string; p256dh: string; auth: string }) => {
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400, urgency: "high" });
        sent++;
      } catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        if (code === 404 || code === 410) { dead++; await sb.from("push_subs").delete().eq("endpoint", s.endpoint); }
      }
    }));
  }
  return { sent, dead };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: cors(req) });
  try {
    if (req.method === "GET") {
      const cfg = await getCfg();
      return json(req, { key: cfg.vapid_public });
    }
    if (req.method !== "POST") return json(req, { error: "method" }, 405);

    const cfg = await getCfg();
    const body = await req.json().catch(() => ({}));
    const event = String(body.event || "");
    const hook = req.headers.get("x-hook-secret") || "";

    if (hook) {
      if (!safeEq(hook, cfg.hook_secret || "")) return json(req, { error: "forbidden" }, 403);
      const msgs = await build(event, body.data || {});
      return json(req, { ok: true, ...(await deliver(msgs, cfg)) });
    }

    if (event === "test") {
      const token = (req.headers.get("authorization") || "").replace(/^Bearer\s+/i, "");
      const { data: u } = await sb.auth.getUser(token);
      const uid = u?.user?.id;
      if (!uid) return json(req, { error: "unauthorized" }, 401);
      const admins = await adminIds();
      if (!admins.includes(uid)) return json(req, { error: "forbidden" }, 403);
      const r = await deliver([{ users: [uid], title: "🔔 إشعار تجريبي", body: "الإشعارات تعمل على هذا الجهاز", url: "/admin.html", tag: "test" }], cfg);
      return json(req, { ok: true, ...r });
    }
    return json(req, { error: "unknown event" }, 400);
  } catch (e) {
    console.error("push error", e);
    return json(req, { error: "server" }, 500);
  }
});
