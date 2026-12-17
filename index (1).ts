import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import webPush from "https://esm.sh/web-push@3.6.7";

// @ts-ignore
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const VAPID_PUBLIC_KEY = Deno.env.get("VAPID_PUBLIC_KEY")!;
const VAPID_PRIVATE_KEY = Deno.env.get("VAPID_PRIVATE_KEY")!;
const VAPID_SUBJECT = Deno.env.get("VAPID_SUBJECT") || "mailto:freddyansyah.saputra@poltekba.ac.id";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

// @ts-ignore
webPush.setVapidDetails(VAPID_SUBJECT, VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY);

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "Method not allowed" }), { status: 405, headers: CORS });
  }

  try {
    const { user_id, title, body, url } = await req.json();
    if (!user_id) {
      return new Response(JSON.stringify({ error: "user_id wajib diisi" }), { status: 400, headers: CORS });
    }

    // Verifikasi pemanggil: harus admin, atau mengirim untuk dirinya sendiri
    const authHeader = req.headers.get("Authorization") || "";
    const userClient = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
      global: { headers: { Authorization: authHeader } },
    });
    const { data: callerData } = await userClient.auth.getUser();
    const caller = callerData?.user;
    if (!caller) {
      return new Response(JSON.stringify({ error: "Tidak terotentikasi" }), { status: 401, headers: CORS });
    }
    const svc = createClient(SUPABASE_URL, SERVICE_ROLE_KEY, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: callerProfile } = await svc.from("users").select("role").eq("id", caller.id).maybeSingle();
    const isAdmin = callerProfile?.role === "admin";
    if (!isAdmin && caller.id !== user_id) {
      return new Response(JSON.stringify({ error: "Tidak berwenang" }), { status: 403, headers: CORS });
    }

    const { data: subs, error: subErr } = await svc
      .from("push_subscriptions")
      .select("id, endpoint, p256dh, auth")
      .eq("user_id", user_id);
    if (subErr) throw subErr;
    if (!subs || !subs.length) {
      return new Response(JSON.stringify({ sent: 0 }), { status: 200, headers: CORS });
    }

    const payload = JSON.stringify({
      title: title || "MESINBOOK",
      body: body || "",
      url: url || "./#inbox",
      icon: "./logo.png",
    });

    let sent = 0;
    for (const s of subs) {
      try {
        // @ts-ignore
        await webPush.sendNotification(
          { endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } },
          payload,
          { TTL: 86400 }
        );
        sent++;
      } catch (e) {
        const status = (e as any)?.statusCode;
        if (status === 410 || status === 404) {
          await svc.from("push_subscriptions").delete().eq("id", s.id);
        }
      }
    }

    return new Response(JSON.stringify({ sent }), { status: 200, headers: CORS });
  } catch (e) {
    return new Response(JSON.stringify({ error: (e as Error).message }), { status: 500, headers: CORS });
  }
});
