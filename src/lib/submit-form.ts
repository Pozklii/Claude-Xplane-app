import { startTransition, type FormEvent } from "react";

/** An onSubmit that runs a form's action without emptying the form.
 *
 * React resets a form's fields once its `action` finishes, even when the
 * action only came back with an error, which would wipe everything typed.
 * Submitting this way leaves the fields alone, so a mistake can be put
 * right; a form that wants emptying after a success calls reset() itself. */
export const submitForm =
  (action: (formData: FormData) => void) =>
  (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const formData = new FormData(event.currentTarget);
    startTransition(() => action(formData));
  };
