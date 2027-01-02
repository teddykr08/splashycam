import type { ReactNode } from "react";
import { boxGotThere, codeIsInShopify, countDelivered, markBoxEmailed, markBoxShipped, markBoxStock, markMailed, markPaid, markSorted } from "./actions";
import { SHOP_TIME_ZONE } from "@/lib/rules";
import { priceText } from "@/lib/store";
import type { Todo, TodoPerson } from "@/lib/todo";

/** This store's Shopify admin. */
export const SHOPIFY = "https://admin.shopify.com/store/nki1un-ai";
const MAIN_PRODUCT = `${SHOPIFY}/products/15565647347941`;

const CANCEL = "tap each name, then More actions → Cancel order, with a full refund. (just Refund won't clear it here.)";

function Press({ action, children, small = false }: { action: () => Promise<void>; children: ReactNode; small?: boolean }) {
  return (
    <form action={action}>
      <button className={small ? "sc-admin__link" : "sc-btn sc-admin__pay"} type="submit">
        {children}
      </button>
    </form>
  );
}

const day = (ymd: string) => new Intl.DateTimeFormat("en-US", { timeZone: SHOP_TIME_ZONE, weekday: "short", month: "short", day: "numeric" }).format(new Date(`${ymd}T20:00:00Z`));
const note = (text: string) => text.replace(/\d{4}-\d{2}-\d{2}/, (d) => day(d));

function People({ list, buttons }: { list: TodoPerson[]; buttons?: (p: TodoPerson) => ReactNode }) {
  return (
    <ul className="sc-todo__people">
      {list.map((p) => (
        <li key={p.orderId}>
          <span>
            <a href={p.depop ? "https://www.depop.com/sellinghub/sold-items/" : `${SHOPIFY}/orders/${p.shopifyId}`} target="_blank" rel="noreferrer">
              {p.name}
            </a>{" "}
            × {p.units}
            {p.note && <span className="sc-admin__small"> · {note(p.note)}</span>}
          </span>
          {buttons && <span className="sc-todo__buttons">{buttons(p)}</span>}
        </li>
      ))}
    </ul>
  );
}

/** What each kind says and does. */
function body(t: Todo): { title: string; how: ReactNode; people?: ReactNode; done?: ReactNode } {
  const who = t.who ?? "a rep";
  const dm = t.instagram ? (
    <a href={`https://www.instagram.com/${t.instagram}/`} target="_blank" rel="noreferrer">
      DM @{t.instagram}
    </a>
  ) : (
    `DM ${who}`
  );
  switch (t.kind) {
    case "stray":
      return {
        title: `${t.people.length} paid for a school box that was off`,
        how: `we don't have their address. ${CANCEL} or email them for it and mail it.`,
        people: <People list={t.people} buttons={(p) => <Press small action={markMailed.bind(null, p.orderId)}>i mailed it</Press>} />,
      };
    case "no":
      return {
        title: `${t.people.length} didn't get theirs`,
        how: "the rep isn't paid for these. refund (Cancel order in Shopify, or refund in Depop and press remove below), send another, or press \"they got it\" if you're sure.",
        people: (
          <People
            list={t.people}
            buttons={(p) => (
              <>
                {p.note?.startsWith("they say") && <Press small action={countDelivered.bind(null, p.orderId)}>they got it</Press>}
                <Press small action={markSorted.bind(null, p.orderId)}>i sent another</Press>
              </>
            )}
          />
        ),
      };
    case "mail":
      return {
        title: `mail ${t.people.length} order${t.people.length === 1 ? "" : "s"}`,
        how: "tap the name. Depop orders: use the label Depop gives you. the rest: buy the label in Shopify (that emails them the tracking). drop it off, then press mailed.",
        people: <People list={t.people} buttons={(p) => <Press small action={markMailed.bind(null, p.orderId)}>mailed</Press>} />,
      };
    case "refund":
      return { title: `refund the ${who} box`, how: `it never filled. ${CANCEL}`, people: <People list={t.people} /> };
    case "ship":
      return {
        title: `ship the ${who} box: ${t.units} mounts`,
        how: `to ${t.address.join(", ") || "(no address, ask them)"}`,
        people: <People list={t.people} />,
        done: <Press action={markBoxShipped.bind(null, t.id!)}>shipped</Press>,
      };
    case "email":
      return {
        title: `tell ${t.people.length} people the ${who} box is on the way`,
        how: "tap each name and press Mark as fulfilled, with the email to the customer on. leave tracking out, it's the host's package.",
        people: <People list={t.people} />,
        done: <Press action={markBoxEmailed.bind(null, t.id!)}>all sent</Press>,
      };
    case "stock":
      return {
        title: `take ${t.units} off your stock`,
        how: (
          <>
            the {who} box doesn&apos;t lower it by itself.{" "}
            <a href={MAIN_PRODUCT} target="_blank" rel="noreferrer">
              open Splashy Cam in Shopify
            </a>
          </>
        ),
        done: <Press action={markBoxStock.bind(null, t.id!)}>done</Press>,
      };
    case "chase":
      return { title: `did the ${who} box get there?`, how: <>it shipped over a week ago and they haven&apos;t said. check the tracking or {dm}.</>, done: <Press action={boxGotThere.bind(null, t.id!)}>it got there</Press> };
    case "mark":
      return { title: `${who} still has ${t.people.length} to mark`, how: <>they&apos;ve had the box a few days. {dm} to mark everyone on their page.</>, people: <People list={t.people} /> };
    case "pay":
      return { title: `pay ${who} ${priceText(t.cents)}`, how: <>on Venmo. they have to be 18. {dm} if you don&apos;t have theirs.</>, done: <Press action={markPaid.bind(null, t.id!)}>paid</Press> };
    case "code":
      return {
        title: `make ${who} work at Shopify's checkout`,
        how: (
          <>
            it already works on our site.{" "}
            <a href={`${SHOPIFY}/discounts`} target="_blank" rel="noreferrer">
              copy another rep&apos;s discount
            </a>{" "}
            and name it {who}.
          </>
        ),
        done: <Press action={codeIsInShopify.bind(null, t.id!)}>i made it</Press>,
      };
  }
}

export function Todos({ todos }: { todos: Todo[] }) {
  return (
    <section className="sc-todo" aria-labelledby="todo">
      <h2 id="todo">To do{todos.length > 0 && ` (${todos.length})`}</h2>
      {todos.length === 0 && <p className="sc-admin__line">nothing right now. things show up here by themselves.</p>}
      {todos.map((t) => {
        const b = body(t);
        return (
          <article key={`${t.kind}-${t.id}`} className={`sc-todo__item${t.urgent ? " sc-todo__item--now" : ""}`}>
            <h3>
              {b.title}
              {t.urgent && <span className="sc-todo__now">now</span>}
            </h3>
            <p>{b.how}</p>
            {b.people}
            {b.done}
          </article>
        );
      })}
    </section>
  );
}
