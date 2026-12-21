import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const hashBuffer = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function getNested(obj: Record<string, unknown>, path: string): unknown {
  return path.split(".").reduce<unknown>((acc, key) => {
    if (acc && typeof acc === "object" && key in acc) {
      return (acc as Record<string, unknown>)[key];
    }
    return undefined;
  }, obj);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("Method not allowed", { status: 405 });
  }

  try {
    const eventsSecret = Deno.env.get("WOMPI_EVENTS_SECRET") ?? "";
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    if (!eventsSecret) {
      return new Response("Missing WOMPI_EVENTS_SECRET", { status: 500 });
    }

    const payload = await req.json();
    const properties: string[] = payload?.signature?.properties ?? [];
    const checksum: string = payload?.signature?.checksum ?? "";
    const timestamp = payload?.timestamp;
    const dataObj = payload?.data ?? {};

    const values = properties.map((prop) => String(getNested(dataObj, prop) ?? "")).join("");
    const expected = await sha256Hex(`${values}${timestamp}${eventsSecret}`);
    if (expected.toLowerCase() !== checksum.toLowerCase()) {
      return new Response("Invalid signature", { status: 401 });
    }

    const tx = dataObj?.transaction;
    if (!tx?.reference) {
      return new Response("Missing reference", { status: 400 });
    }

    const admin = createClient(supabaseUrl, serviceKey);
    const { data: order } = await admin
      .from("payment_orders")
      .select("id, user_id, demo_user_ref, package_tokens, amount_in_cents, status")
      .eq("reference", tx.reference)
      .single();

    if (!order) {
      return new Response("Order not found", { status: 404 });
    }

    const nextStatus = String(tx.status ?? "ERROR");
    await admin
      .from("payment_orders")
      .update({
        status: nextStatus,
        wompi_transaction_id: String(tx.id ?? ""),
        payment_method: String(tx.payment_method_type ?? ""),
        approved_at: nextStatus === "APPROVED" ? new Date().toISOString() : null,
      })
      .eq("id", order.id);

    if (nextStatus === "APPROVED" && Number(tx.amount_in_cents) === Number(order.amount_in_cents)) {
      await admin.from("token_ledger").upsert(
        {
          user_id: order.user_id,
          demo_user_ref: order.demo_user_ref,
          order_id: order.id,
          delta: order.package_tokens,
          reason: `Compra Wompi aprobada (${tx.reference})`,
        },
        { onConflict: "order_id", ignoreDuplicates: true },
      );
    }

    return new Response(JSON.stringify({ ok: true }), {
      headers: { "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(String(e), { status: 500 });
  }
});
