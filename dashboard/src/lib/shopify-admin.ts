/**
 * Server-only Shopify Admin API client, used to create host discount codes.
 * The store comes from env, so moving to a new store is an env change only.
 *
 * Env vars:
 *   SHOPIFY_STORE_DOMAIN          the store's *.myshopify.com domain (required here;
 *                                 no default, so it never writes to the wrong store)
 *   SHOPIFY_ADMIN_ACCESS_TOKEN    an Admin API token with write_discounts, or instead
 *   SHOPIFY_CLIENT_ID + SHOPIFY_CLIENT_SECRET   a Dev Dashboard app installed on the
 *                                 store; a token is fetched with the client
 *                                 credentials grant and reused until it expires
 *   SHOPIFY_API_VERSION           optional, default below
 *
 * `fetchImpl` is injectable so shopify-admin.test.ts can check the exact requests.
 */
import { HOST_CODE_OFF_CENTS } from "./attribution";

export const DEFAULT_API_VERSION = "2026-10";

export interface AdminConfig {
  domain: string;
  apiVersion: string;
  token: string | null;
  clientId: string | null;
  clientSecret: string | null;
}

type Fetch = typeof fetch;

/** The Admin API config, or a reason it can't be used. */
export function readAdminConfig(env: Record<string, string | undefined>): { ok: true; config: AdminConfig } | { ok: false; reason: string } {
  const domain = env.SHOPIFY_STORE_DOMAIN?.trim().toLowerCase() ?? "";
  if (!/^[a-z0-9][a-z0-9-]*\.myshopify\.com$/.test(domain)) {
    return { ok: false, reason: "SHOPIFY_STORE_DOMAIN must be the store's *.myshopify.com domain" };
  }
  const token = env.SHOPIFY_ADMIN_ACCESS_TOKEN?.trim() || null;
  const clientId = env.SHOPIFY_CLIENT_ID?.trim() || null;
  const clientSecret = env.SHOPIFY_CLIENT_SECRET?.trim() || null;
  if (!token && !(clientId && clientSecret)) {
    return { ok: false, reason: "set SHOPIFY_ADMIN_ACCESS_TOKEN, or SHOPIFY_CLIENT_ID and SHOPIFY_CLIENT_SECRET" };
  }
  const apiVersion = env.SHOPIFY_API_VERSION?.trim() || DEFAULT_API_VERSION;
  return { ok: true, config: { domain, apiVersion, token, clientId, clientSecret } };
}

let cached: { key: string; token: string; expiresAt: number } | null = null;

/** The static token, or one from the client credentials grant (cached until a minute before expiry). */
export async function accessToken(config: AdminConfig, fetchImpl: Fetch = fetch, now = Date.now()): Promise<string> {
  if (config.token) return config.token;
  const key = `${config.domain}:${config.clientId}`;
  if (cached && cached.key === key && cached.expiresAt > now) return cached.token;

  const res = await fetchImpl(`https://${config.domain}/admin/oauth/access_token`, {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded", accept: "application/json" },
    body: new URLSearchParams({
      grant_type: "client_credentials",
      client_id: config.clientId!,
      client_secret: config.clientSecret!,
    }).toString(),
  });
  if (!res.ok) throw new Error(`Shopify token request failed: ${res.status}`);
  const body = (await res.json()) as { access_token?: string; expires_in?: number };
  if (!body.access_token) throw new Error("Shopify token response had no access_token");
  cached = { key, token: body.access_token, expiresAt: now + Math.max(0, (body.expires_in ?? 3600) - 60) * 1000 };
  return body.access_token;
}

/** For tests. */
export function clearTokenCache() {
  cached = null;
}

export async function adminGraphql<T>(
  config: AdminConfig,
  query: string,
  variables: Record<string, unknown>,
  fetchImpl: Fetch = fetch,
): Promise<T> {
  const res = await fetchImpl(`https://${config.domain}/admin/api/${config.apiVersion}/graphql.json`, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      accept: "application/json",
      "x-shopify-access-token": await accessToken(config, fetchImpl),
    },
    body: JSON.stringify({ query, variables }),
  });
  if (!res.ok) throw new Error(`Shopify Admin API answered ${res.status}`);
  const body = (await res.json()) as { data?: T; errors?: { message: string }[] };
  if (body.errors?.length) throw new Error(`Shopify Admin API: ${body.errors.map((e) => e.message).join("; ")}`);
  return body.data as T;
}

// Checked against the Admin schema: discountCodeBasicCreate(basicCodeDiscount:
// DiscountCodeBasicInput!) → { codeDiscountNode { id } userErrors { field message code } }.
export const CREATE_HOST_DISCOUNT = /* GraphQL */ `
  mutation CreateHostDiscount($input: DiscountCodeBasicInput!) {
    discountCodeBasicCreate(basicCodeDiscount: $input) {
      codeDiscountNode {
        id
      }
      userErrors {
        field
        message
        code
      }
    }
  }
`;

/** The discountCodeBasicCreate input: $2 off each Ship to me unit, for everyone, no combining. */
export function hostDiscountInput(args: { code: string; hostName: string; hostCode: string; variantId: string; startsAt: Date }) {
  return {
    title: `Host ${args.hostName} (${args.hostCode})`,
    code: args.code,
    startsAt: args.startsAt.toISOString(),
    context: { all: "ALL" },
    customerGets: {
      value: { discountAmount: { amount: (HOST_CODE_OFF_CENTS / 100).toFixed(2), appliesOnEachItem: true } },
      items: { products: { productVariantsToAdd: [`gid://shopify/ProductVariant/${args.variantId}`] } },
    },
    combinesWith: { orderDiscounts: false, productDiscounts: false, shippingDiscounts: false },
  };
}

export type CreateDiscountResult = { ok: true; id: string } | { ok: false; taken: boolean; message: string };

export async function createHostDiscount(
  config: AdminConfig,
  args: Parameters<typeof hostDiscountInput>[0],
  fetchImpl: Fetch = fetch,
): Promise<CreateDiscountResult> {
  type Data = {
    discountCodeBasicCreate: {
      codeDiscountNode: { id: string } | null;
      userErrors: { field: string[] | null; message: string; code: string | null }[];
    };
  };
  const data = await adminGraphql<Data>(config, CREATE_HOST_DISCOUNT, { input: hostDiscountInput(args) }, fetchImpl);
  const { codeDiscountNode, userErrors } = data.discountCodeBasicCreate;
  if (userErrors.length || !codeDiscountNode) {
    return {
      ok: false,
      taken: userErrors.some((e) => e.code === "TAKEN" || e.code === "DUPLICATE"),
      message: userErrors.map((e) => e.message).join("; ") || "no discount returned",
    };
  }
  return { ok: true, id: codeDiscountNode.id };
}

// codeDiscountNodeByCode(code: String!): DiscountCodeNode (case-insensitive).
export const FIND_DISCOUNT_BY_CODE = /* GraphQL */ `
  query FindDiscountByCode($code: String!) {
    codeDiscountNodeByCode(code: $code) {
      id
    }
  }
`;

/** The id of the discount that already uses this code, or null. */
export async function findDiscountIdByCode(config: AdminConfig, code: string, fetchImpl: Fetch = fetch): Promise<string | null> {
  const data = await adminGraphql<{ codeDiscountNodeByCode: { id: string } | null }>(config, FIND_DISCOUNT_BY_CODE, { code }, fetchImpl);
  return data.codeDiscountNodeByCode?.id ?? null;
}
