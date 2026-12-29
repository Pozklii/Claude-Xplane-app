/** A form's error, if its last answer was one. Keyed by the answer, so
 * getting it wrong twice shakes it twice. */
export function FormError({
  state,
  prefix = "",
}: {
  state: { error?: string } | undefined;
  prefix?: string;
}) {
  if (!state?.error) return null;
  return (
    <p
      key={errorKey(state)}
      role="alert"
      className="m-shake text-sm text-red-600 dark:text-red-400"
    >
      {prefix}
      {state.error}
    </p>
  );
}

// A key for each answer object: the same words again are still a new error.
const keys = new WeakMap<object, number>();
let last = 0;
function errorKey(state: object) {
  if (!keys.has(state)) keys.set(state, ++last);
  return keys.get(state);
}
