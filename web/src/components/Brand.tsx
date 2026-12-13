/** MODIFIED by Clover Terminal: Clover's mark and name in the desktop's top bar, and a phone's chart toolbar in its place. */
export function Brand() {
  return (
    <div class="brand">
      <img src="/mark.svg" width="29" height="23" alt="Clover Terminal" />
      <span class="brand-name" aria-hidden="true">
        <b>CLOVER</b>
        <i>
          {[...'TERMINAL'].map((c) => (
            <span>{c}</span>
          ))}
        </i>
      </span>
    </div>
  );
}
