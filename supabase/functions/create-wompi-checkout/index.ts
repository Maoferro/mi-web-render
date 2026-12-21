import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const hashBuffer = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hashBuffer))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const wompiPublicKey = Deno.env.get("WOMPI_PUBLIC_KEY") ?? "pub_prod_uITPA8bDAzK5Zi6AwkfaritZeeQKzdbL";
    const integritySecret = Deno.env.get("WOMPI_INTEGRITY_SECRET") ?? "";

    if (!integritySecret) {
      return new Response(JSON.stringify({ error: "Falta configurar WOMPI_INTEGRITY_SECRET en Supabase." }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { packageTokens, demoUserRef = "", redirectUrl = "" } = await req.json();
    const admin = createClient(supabaseUrl, serviceKey);

    const { data: pkg, error: pkgError } = await admin
      .from("token_packages")
      .select("tokens, amount_cop")
      .eq("tokens", Number(packageTokens))
      .eq("active", true)
      .single();

    if (pkgError || !pkg) {
      return new Response(JSON.stringify({ error: "Paquete de tokens inválido." }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    let userId: string | null = null;
    const authHeader = req.headers.get("Authorization");
    if (authHeader?.startsWith("Bearer ")) {
      const token = authHeader.replace("Bearer ", "");
      const { data: userData } = await admin.auth.getUser(token);
      userId = userData?.user?.id ?? null;
    }

    const amountInCents = pkg.amount_cop * 100;
    const reference = `SDC-${Date.now()}-${crypto.randomUUID().slice(0, 8)}`;

    const { data: order, error: orderError } = await admin
      .from("payment_orders")
      .insert({
        user_id: userId,
        demo_user_ref: String(demoUserRef),
        package_tokens: pkg.tokens,
        amount_in_cents: amountInCents,
        reference,
        status: "PENDING",
      })
      .select("id, reference, amount_in_cents, package_tokens")
      .single();

    if (orderError || !order) {
      return new Response(JSON.stringify({ error: "No se pudo crear la orden de pago." }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const signature = await sha256Hex(`${reference}${amountInCents}COP${integritySecret}`);
    const params = new URLSearchParams({
      "public-key": wompiPublicKey,
      currency: "COP",
      "amount-in-cents": String(amountInCents),
      reference,
      "signature:integrity": signature,
    });
    if (redirectUrl) params.set("redirect-url", redirectUrl);

    const checkoutUrl = `https://checkout.wompi.co/p/?${params.toString()}`;
    return new Response(JSON.stringify({ checkoutUrl, order }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (e) {
    return new Response(JSON.stringify({ error: String(e) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
