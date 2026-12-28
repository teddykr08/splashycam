"use client";

import { useActionState, useState } from "react";
import { reserve, startCheckout, type CheckoutState, type ReserveState } from "../actions";
import type { ReservationField } from "@/lib/launch";
import { GAME_CODE, GAME_CODE_OFF_CENTS, GAME_CODE_OFF_PERCENT, HOST_CODE_OFF_CENTS, HOST_CODE_OFF_PERCENT } from "@/lib/attribution";
import { SHOP_TIME_ZONE, UNIT_PRICE_CENTS, type Delivery } from "@/lib/rules";
import { FIRST_DROP_NOTE, MAX_QUANTITY, priceText } from "@/lib/store";
import { VARIANT_TITLES } from "@/lib/variants";
import { Field, inputProps } from "./Field";
import { Honeypot } from "./Honeypot";

/** What "/" knows about the visitor's host link (looked up on the server). */
export interface Visit {
  hostCode: string | null;
  /** The host's school: shown locked in the reservation form. */
  school: string | null;
  /** School box only through a host link with boxes on (store.deliveryOptions). */
  options: Delivery[];
  /** When their school box stops taking orders (ISO), while it does. */
  boxCloses: string | null;
  /** The rep's discount code, applied at checkout (HOST_CODES on), else null. */
  discountCode: string | null;
}

const HINTS: Record<Delivery, string> = { box: "pick it up from your host", alone: "mailed to you" };

const closeDay = (iso: string) =>
  new Intl.DateTimeFormat("en-US", { timeZone: SHOP_TIME_ZONE, weekday: "short", month: "short", day: "numeric" }).format(new Date(iso));

/**
 * School box / Ship to me. With one option there's nothing to pick, so it just
 * says how it gets to them.
 */
function DeliveryChoice({
  options,
  picked,
  error,
  prices,
  school,
  boxCloses,
  onPick,
}: {
  options: Delivery[];
  picked?: string;
  error?: string;
  /** The buy form tracks the pick for its total. */
  onPick?: (d: Delivery) => void;
  school?: string | null;
  boxCloses?: string | null;
  /** Only passed once the store is open. */
  prices?: Record<Delivery, string>;
}) {
  if (options.length === 1) {
    const only = options[0];
    // Buy flow: "Ship to me · $19.99 · free shipping". Reservations: no price.
    return prices ? (
      <p className="sc-delivery__only sc-delivery__only--priced">{`${VARIANT_TITLES[only]} · ${prices[only]}`}</p>
    ) : (
      <p className="sc-hint sc-delivery__only">{`${VARIANT_TITLES[only]}: ${HINTS[only]}.`}</p>
    );
  }
  return (
    <fieldset className="sc-field-group sc-delivery" aria-describedby={error ? "delivery-error" : undefined}>
      <legend className="sc-label">How do you want it?</legend>
      <div className="sc-delivery__options">
        {options.map((d) => (
          <label key={d} className="sc-delivery__option">
            <input type="radio" name="delivery" value={d} defaultChecked={picked === d} onChange={() => onPick?.(d)} required />
            <span>
              <strong>{d === "box" && prices && school ? `School box · ${school}` : VARIANT_TITLES[d]}</strong>
              <small>{d === "box" && boxCloses ? `${HINTS[d]} · order by ${closeDay(boxCloses)}` : HINTS[d]}</small>
              {prices && <span className="sc-delivery__price">{prices[d]}</span>}
            </span>
          </label>
        ))}
      </div>
      {error && (
        <p className="sc-error" id="delivery-error">
          {error}
        </p>
      )}
    </fieldset>
  );
}

const reserveInitial: ReserveState = { status: "idle" };

/** The free reservation: "reserve yours, pay at launch". No quantity, no payment. */
export function ReserveForm({ visit }: { visit: Visit }) {
  const [state, action, pending] = useActionState(reserve, reserveInitial);

  if (state.status === "done") {
    return (
      <p className="sc-done" role="status">
        {state.already ? "you're already reserved." : "you're reserved."} we&apos;ll DM you when it drops.
      </p>
    );
  }

  const errors: Partial<Record<ReservationField, string>> = state.status === "error" ? (state.errors ?? {}) : {};
  const values: Partial<Record<ReservationField, string>> = state.status === "error" ? (state.values ?? {}) : {};
  const formError = state.status === "error" ? state.message : null;

  return (
    <form action={action} className="sc-card sc-order-form">
      <Honeypot />
      {visit.hostCode && <input type="hidden" name="host" value={visit.hostCode} />}
      <Field id="name" label="Your name" error={errors.name}>
        <input {...inputProps("name", errors, values)} autoComplete="name" required maxLength={100} />
      </Field>
      <Field id="instagram" label="Instagram handle" error={errors.instagram}>
        <input {...inputProps("instagram", errors, values)} placeholder="@yourhandle" autoCapitalize="off" spellCheck={false} required />
      </Field>
      <Field id="email" label="Email (optional)" error={errors.email}>
        <input {...inputProps("email", errors, values)} type="email" autoComplete="email" autoCapitalize="off" spellCheck={false} />
      </Field>
      {visit.school ? (
        <Field id="school" label="School">
          <input id="school" className="sc-field sc-field--locked" value={visit.school} readOnly aria-readonly="true" />
        </Field>
      ) : (
        <Field id="school" label="School" error={errors.school}>
          <input {...inputProps("school", errors, values)} autoComplete="organization" required maxLength={120} />
        </Field>
      )}
      <DeliveryChoice options={visit.options} picked={values.delivery} error={errors.delivery} />

      {formError && (
        <p className="sc-error" role="alert">
          {formError}
        </p>
      )}
      <button className="sc-btn sc-btn--wide" type="submit" disabled={pending}>
        {pending ? "Reserving…" : "Reserve mine"}
      </button>
    </form>
  );
}

const checkoutInitial: CheckoutState = { status: "idle" };

/**
 * The buy page form (only when STORE_OPEN): delivery (only if School box is
 * offered) + quantity 1-MAX_QUANTITY → total → Shopify checkout via the
 * existing cart permalink, with the host link as a hidden field.
 */
export function BuyForm({ visit, prices, won = false }: { visit: Visit; prices: Record<Delivery, string>; won?: boolean }) {
  const [state, action, pending] = useActionState(startCheckout, checkoutInitial);
  const [qty, setQty] = useState(1);
  const [picked, setPicked] = useState<Delivery>(visit.options[0]);
  // The rep's code takes 12.5% off each Ship to me unit at checkout; show the same total here,
  // with the full price crossed out next to it.
  // Winning the scope game takes 10% off instead, when there's no rep code.
  const code = visit.discountCode
    ? { name: visit.discountCode, percent: HOST_CODE_OFF_PERCENT, cents: HOST_CODE_OFF_CENTS }
    : won
      ? { name: GAME_CODE, percent: GAME_CODE_OFF_PERCENT, cents: GAME_CODE_OFF_CENTS }
      : null;
  const off = code && picked === "alone" ? code.cents : 0;
  const unit = UNIT_PRICE_CENTS[picked] - off;
  const total = priceText(unit * qty);
  const fullTotal = priceText(UNIT_PRICE_CENTS[picked] * qty);
  const saved = priceText(off * qty);
  const clamp = (n: number) => Math.min(MAX_QUANTITY, Math.max(1, Math.round(n) || 1));

  return (
    <form action={action} className="sc-card sc-order-form sc-buyform">
      {visit.hostCode && <input type="hidden" name="host" value={visit.hostCode} />}
      {won && <input type="hidden" name="game" value="1" />}
      <DeliveryChoice
        options={visit.options}
        picked={picked}
        prices={code ? { ...prices, alone: `${priceText(UNIT_PRICE_CENTS.alone - code.cents)} · free shipping` } : prices}
        school={visit.school}
        boxCloses={visit.boxCloses} onPick={setPicked} />
      {picked === "box" && (
        <p className="sc-hint">you pay now. everyone&apos;s comes in one box to your host, and they hand you yours before the game.</p>
      )}
      <div className="sc-field-group">
        <label className="sc-label" htmlFor="quantity">
          How many?
        </label>
        <div className="sc-qty">
          <button type="button" className="sc-qty__btn" aria-label="One less" onClick={() => setQty((q) => clamp(q - 1))} disabled={qty <= 1}>
            −
          </button>
          <input
            id="quantity"
            name="quantity"
            className="sc-field sc-qty__input"
            type="number"
            inputMode="numeric"
            min={1}
            max={MAX_QUANTITY}
            value={qty}
            onChange={(e) => setQty(clamp(Number(e.target.value)))}
            required
          />
          <button
            type="button"
            className="sc-qty__btn"
            aria-label="One more"
            onClick={() => setQty((q) => clamp(q + 1))}
            disabled={qty >= MAX_QUANTITY}
          >
            +
          </button>
        </div>
      </div>
      {off > 0 && code && (
        <p className="sc-codeline">
          code <strong>{code.name}</strong> applied · {code.percent}% off · you save {saved}
        </p>
      )}
      <p className="sc-total" aria-live="polite">
        <span>Total</span>
        <span className="sc-total__amount">
          {off > 0 && <s className="sc-total__was">{fullTotal}</s>}
          <strong>{total}</strong>
        </span>
      </p>
      {state.status === "error" && (
        <p className="sc-error" role="alert">
          {state.message}
        </p>
      )}
      <p className="sc-drop">{FIRST_DROP_NOTE}</p>
      <button className="sc-btn sc-btn--wide sc-buynow sc-buynow--checkout" type="submit" disabled={pending}>
        {pending ? "One sec…" : `Checkout · ${total}`}
      </button>
    </form>
  );
}
