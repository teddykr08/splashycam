/**
 * "got a code?" on the buy page. Codes have to go in here, not only at Shopify's
 * checkout: this is what credits the rep and shows their School box (a separate
 * Shopify product a checkout code can't switch to). A plain GET form: /buy?code=67.
 */
export function CodeForm({ tried }: { tried: string | null }) {
  return (
    <form action="/buy#get-yours" method="get" className="sc-codeform">
      <label className="sc-label" htmlFor="code">
        got a code from your host?
      </label>
      <div className="sc-codeform__row">
        <input
          id="code"
          name="code"
          className="sc-field"
          defaultValue={tried ?? ""}
          placeholder="their code"
          maxLength={40}
          required
          autoCapitalize="characters"
          autoComplete="off"
          spellCheck={false}
          aria-describedby={tried ? "code-error" : undefined}
        />
        <button className="sc-btn sc-codeform__btn" type="submit">
          Apply
        </button>
      </div>
      {tried && (
        <p className="sc-error" id="code-error" role="alert">
          that code didn&apos;t work. check the spelling with your host.
        </p>
      )}
    </form>
  );
}
