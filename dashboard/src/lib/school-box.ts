/**
 * Server-only: the School box list in /admin. A box is turned on per rep with a
 * school and a game date; it takes orders until 7 days before the game
 * (rules.boxClosesAt), then the owner ships everything in it to the rep.
 */
import { normalizeSchool, parseDate } from "./launch";
import { boxClosesAt, BOX_FULL_AT, HOST_CUT_CENTS } from "./rules";
import type { Db } from "./supabase/admin";

export interface BoxOrder {
  id: string;
  buyer_name: string;
  units: number;
}
export interface BoxView {
  id: string;
  code: string | null;
  school: string | null;
  closesAt: string | null;
  orders: BoxOrder[];
  units: number;
  /** What the rep earns on this box. */
  cutCents: number;
  /** 5 or more orders: the goal we tell reps. A smaller box still ships. */
  full: boolean;
}

/** Every open box with its live orders, oldest first. */
export async function loadOpenBoxes(db: Db): Promise<BoxView[]> {
  const boxes = await db.from("boxes").select("id, host_id, opened_at").eq("status", "open").order("opened_at", { ascending: true });
  if (boxes.error) throw boxes.error;
  if (!boxes.data?.length) return [];
  const [hosts, orders] = await Promise.all([
    db.from("hosts").select("id, discount_code, school, game_starts_at").in("id", boxes.data.map((b) => b.host_id)),
    db.from("orders").select("id, box_id, buyer_name, units, status").in("box_id", boxes.data.map((b) => b.id)).neq("status", "cancelled"),
  ]);
  if (hosts.error) throw hosts.error;
  if (orders.error) throw orders.error;
  return boxes.data.map((b) => {
    const host = hosts.data?.find((h) => h.id === b.host_id);
    const mine = (orders.data ?? []).filter((o) => o.box_id === b.id);
    const units = mine.reduce((n, o) => n + o.units, 0);
    return {
      id: b.id,
      code: host?.discount_code ?? null,
      school: host?.school ?? null,
      closesAt: boxClosesAt(host?.game_starts_at ?? null)?.toISOString() ?? null,
      orders: mine.map(({ id, buyer_name, units }) => ({ id, buyer_name, units })),
      units,
      cutCents: units * HOST_CUT_CENTS.box,
      full: mine.length >= BOX_FULL_AT,
    };
  });
}

/** The /admin box form: a school and a real game date more than a week away. */
export function parseBoxForm(schoolRaw: string, dateRaw: string, now: Date): { ok: true; school: string; gameStartsAt: string } | { ok: false; message: string } {
  const school = normalizeSchool(schoolRaw);
  if (!school || school.length > 120) return { ok: false, message: "Add the school's name." };
  const date = parseDate(dateRaw);
  if (!date) return { ok: false, message: "Pick the day the game starts." };
  // Late that evening Pacific, so "order by Mon, Jan 11" includes all of Monday.
  const evening = new Date(`${date}T06:59:00.000Z`);
  evening.setUTCDate(evening.getUTCDate() + 1);
  const gameStartsAt = evening.toISOString();
  if (now >= boxClosesAt(gameStartsAt)!) {
    return { ok: false, message: "The box closes 7 days before the game, so the game has to be more than a week away." };
  }
  return { ok: true, school, gameStartsAt };
}
