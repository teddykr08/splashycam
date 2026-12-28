/**
 * Tests only: a tiny in-memory stand-in for the Supabase client, covering the
 * query shapes the server code uses (select/insert/update/delete, eq/in/is/not/order,
 * maybeSingle/single, rpc). `tables` is mutated in place so tests can inspect it.
 */
import type { Db } from "../supabase/admin";

export type Row = Record<string, unknown>;
type Rpc = (args: Record<string, unknown>, tables: Record<string, Row[]>) => unknown;

/** unique: columns per table that reject a duplicate insert (23505); defaults: column defaults per table. */
export interface FakeDbOptions {
  unique?: Record<string, string[]>;
  defaults?: Record<string, () => Row>;
}
type Result = { data: unknown; error: { code: string; message: string } | null };

export function fakeDb(tables: Record<string, Row[]>, rpcs: Record<string, Rpc> = {}, opts: FakeDbOptions = {}): Db {
  class Query implements PromiseLike<Result> {
    private filters: ((r: Row) => boolean)[] = [];
    private toInsert: Row | null = null;
    private patch: Row | null = null;
    private remove = false;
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
    neq(col: string, v: unknown) {
      this.filters.push((r) => r[col] !== v);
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
      this.toInsert = { id: `${this.table}-${(tables[this.table] ??= []).length + 1}`, ...opts.defaults?.[this.table]?.(), ...row };
      return this;
    }
    update(patch: Row) {
      this.patch = patch;
      return this;
    }
    delete() {
      this.remove = true;
      return this;
    }
    private clash(): Result["error"] {
      const row = this.toInsert;
      if (!row) return null;
      const col = (opts.unique?.[this.table] ?? []).find((c) => row[c] != null && tables[this.table].some((r) => r[c] === row[c]));
      return col ? { code: "23505", message: `duplicate key value violates unique constraint "${this.table}_${col}_key"` } : null;
    }
    private rows() {
      if (this.toInsert) {
        tables[this.table].push(this.toInsert);
        return [this.toInsert];
      }
      const hit = (tables[this.table] ?? []).filter((r) => this.filters.every((f) => f(r)));
      if (this.patch) for (const r of hit) Object.assign(r, this.patch);
      if (this.remove) tables[this.table] = (tables[this.table] ?? []).filter((r) => !hit.includes(r));
      return hit;
    }
    maybeSingle(): Promise<Result> {
      const error = this.clash();
      return Promise.resolve(error ? { data: null, error } : { data: this.rows()[0] ?? null, error: null });
    }
    single() {
      return this.maybeSingle();
    }
    then<A, B>(ok?: ((v: Result) => A | PromiseLike<A>) | null, bad?: ((e: unknown) => B | PromiseLike<B>) | null) {
      const error = this.clash();
      return Promise.resolve<Result>(error ? { data: null, error } : { data: this.rows(), error: null }).then(ok, bad);
    }
  }
  return {
    from: (t: string) => new Query(t),
    rpc: (name: string, args: Record<string, unknown>) => Promise.resolve({ data: rpcs[name]?.(args, tables) ?? null, error: null }),
  } as unknown as Db;
}
