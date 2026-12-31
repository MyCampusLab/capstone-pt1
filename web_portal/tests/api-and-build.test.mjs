import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import {
  buildGoogleOAuthUrl,
  clearSession,
  createOnlineBooking,
  createPkceChallenge,
  deleteAccountPermanent,
  exchangeOAuthPkceCode,
  fetchAuthProviders,
  fetchMyBookings,
  mapAuthError,
  mapBookingError,
  mapDeleteError,
} from "../assets/js/api.js";
import { buildWhatsAppUrl, sanitizeHttpsUrl } from "../assets/js/config.js";
import { validatePublicBuildConfig } from "../scripts/build.mjs";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const distDir = path.resolve(__dirname, "..", "dist");

const testCfg = {
  supabaseUrl: "https://example.supabase.co",
  supabaseAnonKey: "anon-key-value-for-mock-test-1234567890",
  supportWhatsapp: "081234567890",
};

describe("config URL safety", () => {
  it("accepts https only and rejects javascript/http/data schemes", () => {
    assert.equal(sanitizeHttpsUrl("https://geges.id/app.apk"), "https://geges.id/app.apk");
    assert.equal(sanitizeHttpsUrl("http://geges.id/app.apk"), "");
    assert.equal(sanitizeHttpsUrl("javascript:alert(1)"), "");
    assert.equal(sanitizeHttpsUrl("data:text/html,hi"), "");
  });

  it("normalizes Indonesian WhatsApp numbers and rejects malformed values", () => {
    assert.equal(
      buildWhatsAppUrl("Halo", testCfg),
      "https://wa.me/6281234567890?text=Halo",
    );
    assert.equal(buildWhatsAppUrl("Halo", { supportWhatsapp: "12345" }), "");
    assert.equal(buildWhatsAppUrl("Halo", { supportWhatsapp: "javascript:alert(1)" }), "");
  });
});

describe("API error mapping and request contracts", () => {
  it("maps booking, delete-account, and auth error codes to clear Indonesian messages", () => {
    assert.match(mapBookingError("tenant_closed"), /tutup/i);
    assert.match(mapBookingError("idempotency_key_conflict"), /bentrok/i);
    assert.match(mapBookingError("invalid_tenant_qris"), /Transfer Manual/i);
    assert.match(mapBookingError("cash_not_allowed_for_online_booking"), /Mode Solo/i);
    assert.match(mapBookingError("subscription_readonly"), /baca-saja/i);

    assert.match(mapDeleteError("invalid_confirmation"), /HAPUS/);
    assert.match(mapDeleteError("super_admin_cannot_self_delete"), /Super Admin/);
    assert.match(mapDeleteError("sole_owner_cannot_delete"), /satu-satunya pemilik/i);
    assert.match(mapDeleteError("active_booking_blocks_delete"), /antrean aktif/i);

    assert.match(mapAuthError("Invalid login credentials"), /tidak cocok/i);
    assert.match(mapAuthError("Email not confirmed"), /belum dikonfirmasi/i);
    assert.match(
      mapAuthError("Unsupported provider: provider is not enabled"),
      /Google belum diaktifkan/i,
    );
    assert.match(mapAuthError("access_denied"), /dibatalkan/i);
  });

  it("builds PKCE challenge, Google OAuth URL, provider lookup, and code exchange", async () => {
    const pkce = await createPkceChallenge();
    assert.ok(pkce.verifier.length >= 43);
    assert.equal(pkce.challenge.length, 43);
    assert.doesNotMatch(pkce.verifier, /[+/=]/);
    assert.doesNotMatch(pkce.challenge, /[+/=]/);

    const oauthUrl = new URL(
      buildGoogleOAuthUrl({
        redirectTo: "https://geges-smartbarber.pages.dev/antrean/?toko=febrian-barbershop",
        codeChallenge: pkce.challenge,
        config: testCfg,
      }),
    );
    assert.equal(oauthUrl.origin, "https://example.supabase.co");
    assert.equal(oauthUrl.pathname, "/auth/v1/authorize");
    assert.equal(oauthUrl.searchParams.get("provider"), "google");
    assert.equal(oauthUrl.searchParams.get("code_challenge_method"), "s256");
    assert.equal(oauthUrl.searchParams.get("code_challenge"), pkce.challenge);
    assert.equal(oauthUrl.searchParams.get("prompt"), "select_account");
    assert.equal(
      oauthUrl.searchParams.get("redirect_to"),
      "https://geges-smartbarber.pages.dev/antrean/?toko=febrian-barbershop",
    );

    const providers = await fetchAuthProviders({
      config: testCfg,
      fetchImpl: async () =>
        new Response(JSON.stringify({ external: { google: true, email: true } }), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        }),
    });
    assert.deepEqual(providers, { google: true, email: true });

    let seenUrl = "";
    let seenInit = null;
    const session = await exchangeOAuthPkceCode("auth-code-123", pkce.verifier, {
      config: testCfg,
      fetchImpl: async (url, init) => {
        seenUrl = url;
        seenInit = init;
        return new Response(
          JSON.stringify({
            access_token: "google-access-token",
            refresh_token: "google-refresh-token",
            expires_in: 3600,
            user: { id: "u-google", email: "user@gmail.com" },
          }),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      },
    });
    assert.equal(seenUrl, "https://example.supabase.co/auth/v1/token?grant_type=pkce");
    assert.equal(seenInit.method, "POST");
    assert.deepEqual(JSON.parse(seenInit.body), {
      auth_code: "auth-code-123",
      code_verifier: pkce.verifier,
    });
    assert.equal(session.accessToken, "google-access-token");
    assert.equal(session.user.email, "user@gmail.com");
    clearSession();
  });

  it("sends expected headers and body for createOnlineBooking", async () => {
    let seenUrl = "";
    let seenInit = null;
    const mockFetch = async (url, init) => {
      seenUrl = url;
      seenInit = init;
      return new Response(JSON.stringify({ reservation_id: "res-1", ticket_number: "S-01" }), {
        status: 201,
        headers: { "Content-Type": "application/json" },
      });
    };

    const payload = { tenant_id: "t1", service_id: "s1", booking_type: "online" };
    const result = await createOnlineBooking(payload, "web-idem-1234", "tok-abc", {
      fetchImpl: mockFetch,
      config: testCfg,
    });
    assert.equal(result.ticket_number, "S-01");
    assert.equal(seenUrl, "https://example.supabase.co/functions/v1/book-queue");
    assert.equal(seenInit.method, "POST");
    assert.equal(seenInit.headers.Authorization, "Bearer tok-abc");
    assert.equal(seenInit.headers.apikey, testCfg.supabaseAnonKey);
    assert.equal(seenInit.headers["Idempotency-Key"], "web-idem-1234");
    assert.deepEqual(JSON.parse(seenInit.body), payload);
  });

  it("sends HAPUS payload and clears memory session on deleteAccountPermanent", async () => {
    let seenInit = null;
    const mockFetch = async (_url, init) => {
      seenInit = init;
      return new Response(JSON.stringify({ deleted: true }), { status: 200 });
    };
    const res = await deleteAccountPermanent("HAPUS", "tok-del", {
      fetchImpl: mockFetch,
      config: testCfg,
    });
    assert.equal(res.deleted, true);
    assert.equal(seenInit.method, "POST");
    assert.equal(seenInit.headers.Authorization, "Bearer tok-del");
    assert.deepEqual(JSON.parse(seenInit.body), { confirmation: "HAPUS" });
    clearSession();
  });

  it("surfaces mapped error code on non-2xx deleteAccountPermanent response", async () => {
    const mockFetch = async () =>
      new Response(JSON.stringify({ error: "active_booking_blocks_delete" }), { status: 409 });
    await assert.rejects(
      () =>
        deleteAccountPermanent("HAPUS", "tok-del", {
          fetchImpl: mockFetch,
          config: testCfg,
        }),
      /antrean aktif/i,
    );
  });

  it("queries v_customer_bookings with Authorization header for fetchMyBookings", async () => {
    let seenUrl = "";
    let seenInit = null;
    const mockFetch = async (url, init) => {
      seenUrl = url;
      seenInit = init;
      return new Response(JSON.stringify([{ id: "res-9", ticket_number: "S-09" }]), {
        status: 200,
        headers: { "Content-Type": "application/json" },
      });
    };
    const rows = await fetchMyBookings("user-1", "tok-user", {
      fetchImpl: mockFetch,
      config: testCfg,
    });
    assert.equal(rows.length, 1);
    assert.equal(rows[0].ticket_number, "S-09");
    assert.match(seenUrl, /\/rest\/v1\/v_customer_bookings\?customer_id=eq\.user-1/);
    assert.equal(seenInit.headers.Authorization, "Bearer tok-user");
    assert.equal(seenInit.headers.apikey, testCfg.supabaseAnonKey);
  });
});

describe("build config safety and production enforcement", () => {
  it("rejects sb_secret_ keys even when requireConfig is false", () => {
    assert.throws(
      () =>
        validatePublicBuildConfig(
          {
            SUPABASE_URL: "https://example.supabase.co",
            SUPABASE_ANON_KEY: "sb_secret_not_allowed_in_browser_123456",
          },
          { requireConfig: false },
        ),
      /kunci privat/i,
    );
  });

  it("rejects JWT payload with role service_role", () => {
    const header = Buffer.from(JSON.stringify({ alg: "HS256", typ: "JWT" })).toString("base64url");
    const payload = Buffer.from(JSON.stringify({ role: "service_role", ref: "demo" })).toString(
      "base64url",
    );
    const syntheticToken = `${header}.${payload}.unsigned_test_sig`;
    assert.throws(
      () =>
        validatePublicBuildConfig(
          {
            SUPABASE_URL: "https://example.supabase.co",
            SUPABASE_ANON_KEY: syntheticToken,
          },
          { requireConfig: false },
        ),
      /service_role/i,
    );
  });

  it("rejects non-https SUPABASE_URL", () => {
    assert.throws(
      () =>
        validatePublicBuildConfig(
          {
            SUPABASE_URL: "http://example.supabase.co",
            SUPABASE_ANON_KEY: "anon-key-value-for-mock-test-1234567890",
          },
          { requireConfig: true },
        ),
      /https:\/\//i,
    );
  });

  it("rejects missing SUPABASE_URL or SUPABASE_ANON_KEY when requireConfig is true", () => {
    assert.throws(
      () => validatePublicBuildConfig({}, { requireConfig: true }),
      /SUPABASE_URL.*SUPABASE_ANON_KEY/,
    );
    assert.throws(
      () =>
        validatePublicBuildConfig(
          { SUPABASE_URL: "https://example.supabase.co" },
          { requireConfig: true },
        ),
      /SUPABASE_ANON_KEY/,
    );
  });

  it("accepts valid https URL and public anon key when requireConfig is true", () => {
    const res = validatePublicBuildConfig(
      {
        SUPABASE_URL: "https://example.supabase.co",
        SUPABASE_ANON_KEY: "anon-key-value-for-mock-test-1234567890",
      },
      { requireConfig: true },
    );
    assert.equal(res.hasSupabase, true);
    assert.equal(res.config.SUPABASE_URL, "https://example.supabase.co");
  });
});

describe("dist build integrity, compliance, and CSP hygiene", () => {
  const routes = [
    "index.html",
    "404.html",
    "antrean/index.html",
    "mitra/index.html",
    "hapus-akun/index.html",
    "privasi/index.html",
    "syarat/index.html",
  ];

  it("contains all 6 routes, vendor qrcode, 9 fonts, 2 brand SVGs, and deploy configs", () => {
    for (const rel of routes) {
      assert.ok(fs.existsSync(path.join(distDir, rel)), `Missing ${rel}`);
    }
    assert.ok(fs.existsSync(path.join(distDir, "assets/vendor/qrcode.js")));
    assert.ok(fs.existsSync(path.join(distDir, "_headers")));
    assert.ok(fs.existsSync(path.join(distDir, "vercel.json")));
    assert.ok(fs.existsSync(path.join(distDir, "public-config.js")));

    const fonts = fs.readdirSync(path.join(distDir, "assets/fonts")).filter((f) => f.endsWith(".ttf"));
    assert.equal(fonts.length, 9);
    const svgs = fs.readdirSync(path.join(distDir, "assets/brand")).filter((f) => f.endsWith(".svg"));
    assert.equal(svgs.length, 2);
    const visuals = fs.readdirSync(path.join(distDir, "assets/visuals")).filter((f) => f.endsWith(".webp"));
    assert.equal(visuals.length, 7);
  });

  it("includes Play Store Account Deletion and UU PDP required static disclosures", () => {
    const hapusHtml = fs.readFileSync(path.join(distDir, "hapus-akun/index.html"), "utf8");
    assert.match(hapusHtml, /Geges SmartBarber/);
    assert.match(hapusHtml, /SmartBarber Partner/);
    assert.match(hapusHtml, /HAPUS/);
    assert.match(hapusHtml, /90 hari/);
    assert.match(hapusHtml, /kyc-documents/);
    assert.match(hapusHtml, /id="delete-google-btn"/);

    const privasiHtml = fs.readFileSync(path.join(distDir, "privasi/index.html"), "utf8");
    assert.match(privasiHtml, /UU No\. 27 Tahun 2022/);
    assert.match(privasiHtml, /KTP\/KYC/);
    assert.match(privasiHtml, /90 hari/);

    const syaratHtml = fs.readFileSync(path.join(distDir, "syarat/index.html"), "utf8");
    assert.match(syaratHtml, /3×24 jam kerja/);
    assert.doesNotMatch(syaratHtml, /Febrian Barbershop/);

    const indexHtml = fs.readFileSync(path.join(distDir, "index.html"), "utf8");
    assert.match(indexHtml, /Antre cukur/);
    assert.match(indexHtml, /id="hero-live-desk"/);
    assert.match(indexHtml, /data-ui/);
    assert.match(indexHtml, /id="cara-kerja"/);
    assert.match(indexHtml, /id="stage-slider"/);
    assert.match(indexHtml, /id="barbershop-aktif"/);
    assert.match(indexHtml, /id="ekosistem"/);
    assert.match(indexHtml, /id="demo-settle-btn"/);
    assert.match(indexHtml, /id="faq"/);
    assert.match(indexHtml, /id="quick-launch-form"/);
    assert.match(indexHtml, /SmartBarber Partner/);
    assert.doesNotMatch(indexHtml, /text-size-toggle/);
    const headerMatch = indexHtml.match(/<header[\s\S]*?<\/header>/i);
    assert.ok(headerMatch, "Missing <header> in index.html");
    assert.doesNotMatch(headerMatch[0], /\/hapus-akun\//);
    const footerMatch = indexHtml.match(/<footer[\s\S]*?<\/footer>/i);
    assert.ok(footerMatch, "Missing <footer> in index.html");
    assert.match(footerMatch[0], /href="\/hapus-akun\/"/);

    const antreanHtml = fs.readFileSync(path.join(distDir, "antrean/index.html"), "utf8");
    assert.match(antreanHtml, /pay-cash-radio/);
    assert.match(antreanHtml, /Bayar di Toko \(Mode Solo\)/);
    assert.match(antreanHtml, /id="auth-dialog"/);
    assert.match(antreanHtml, /id="google-signin-btn"/);
    assert.match(antreanHtml, /id="my-tickets-section"/);
    assert.doesNotMatch(antreanHtml, /text-size-toggle/);
    assert.match(antreanHtml, /class="skip-link"/);
    const antreanHeader = antreanHtml.match(/<header[\s\S]*?<\/header>/i);
    assert.ok(antreanHeader, "Missing <header> in antrean/index.html");
    assert.doesNotMatch(antreanHeader[0], /\/hapus-akun\//);
    const antreanFooter = antreanHtml.match(/<footer[\s\S]*?<\/footer>/i);
    assert.ok(antreanFooter, "Missing <footer> in antrean/index.html");
    assert.match(antreanFooter[0], /href="\/hapus-akun\/"/);

    const mitraHtml = fs.readFileSync(path.join(distDir, "mitra/index.html"), "utf8");
    assert.match(mitraHtml, /id="alat-mitra"/);
    assert.match(mitraHtml, /onboarding_3d_partner_1\.webp/);
    assert.doesNotMatch(mitraHtml, /text-size-toggle/);
    const mitraHeader = mitraHtml.match(/<header[\s\S]*?<\/header>/i);
    assert.ok(mitraHeader, "Missing <header> in mitra/index.html");
    assert.doesNotMatch(mitraHeader[0], /\/hapus-akun\//);
    const mitraFooter = mitraHtml.match(/<footer[\s\S]*?<\/footer>/i);
    assert.ok(mitraFooter, "Missing <footer> in mitra/index.html");
    assert.match(mitraFooter[0], /href="\/hapus-akun\/"/);
  });

  it("contains zero inline scripts, zero inline styles, and zero hardcoded JWTs", () => {
    function walk(dir) {
      const out = [];
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) out.push(...walk(full));
        else out.push(full);
      }
      return out;
    }

    for (const file of walk(distDir)) {
      const ext = path.extname(file).toLowerCase();
      if (![".html", ".js", ".mjs", ".css", ".json"].includes(ext)) continue;
      const content = fs.readFileSync(file, "utf8");
      if (ext === ".html") {
        // Inline scripts have no src attribute or non-empty body between tags.
        const inlineScripts = [...content.matchAll(/<script\b(?![^>]*\bsrc=)[^>]*>/gi)];
        assert.equal(inlineScripts.length, 0, `Inline <script> found in ${file}`);
        assert.equal(/\sstyle\s*=/i.test(content), false, `Inline style= found in ${file}`);
      }
      // Guard against accidentally committing live JWTs (eyJ...).
      assert.equal(/eyJ[A-Za-z0-9_-]{10,}\./.test(content), false, `JWT-like token found in ${file}`);
    }
  });
});
