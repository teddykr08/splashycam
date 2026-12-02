/**
 * Tests only: a tiny in-memory stand-in for the Supabase client, covering the
 * query shapes the server code uses (select/insert/update, eq/in/is/not/order,
 * maybeSingle/single, rpc). `tables` is mutated in place so tests can inspect it.
 */
import type { Db } from "../supabase/admin";

export type Row = Record<string, unknown>;
type Rpc = (args: Record<string, unknown>, tables: Record<string, Row[]>) => unknown;

export function fakeDb(tables: Record<string, Row[]>, rpcs: Record<string, Rpc> = {}): Db {
  class Query implements PromiseLike<{ data: unknown; error: null }> {
    private filters: ((r: Row) => boolean)[] = [];
    private toInsert: Row | null = null;
    private patch: Row | null = null;
    constructor(private table: string) {}
    select() {
      return this;
    }
    order() {
      return this;
    }
    eq(col: string, v: unknown) {
      this.filters.push((r) => r[col] === v);
      return this;
    }
    in(col: string, vs: unknown[]) {
      this.filters.push((r) => vs.includes(r[col]));
      return this;
    }
    is(col: string, v: unknown) {
      this.filters.push((r) => (r[col] ?? null) === v);
      return this;
    }
    not(col: string, op: string, v: unknown) {
      if (op === "is") this.filters.push((r) => (r[col] ?? null) !== v);
      return this;
    }
    insert(row: Row) {
      this.toInsert = { id: `${this.table}-${(tables[this.table] ??= []).length + 1}`, ...row };
      return this;
    }
    update(patch: Row) {
      this.patch = patch;
      return this;
    }
    private rows() {
      if (this.toInsert) {
        tables[this.table].push(this.toInsert);
        return [this.toInsert];
      }
      const hit = (tables[this.table] ?? []).filter((r) => this.filters.every((f) => f(r)));
      if (this.patch) for (const r of hit) Object.assign(r, this.patch);
      return hit;
    }
    maybeSingle() {
      return Promise.resolve({ data: this.rows()[0] ?? null, error: null });
    }
    single() {
      return this.maybeSingle();
    }
    then<A, B>(ok?: ((v: { data: unknown; error: null }) => A | PromiseLike<A>) | null, bad?: ((e: unknown) => B | PromiseLike<B>) | null) {
      return Promise.resolve({ data: this.rows(), error: null as null }).then(ok, bad);
    }
  }
  return {
    from: (t: string) => new Query(t),
    rpc: (name: string, args: Record<string, unknown>) => Promise.resolve({ data: rpcs[name]?.(args, tables) ?? null, error: null }),
  } as unknown as Db;
}
