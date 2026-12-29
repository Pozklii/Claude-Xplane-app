"use client";

import { useActionState } from "react";
import { submitForm } from "@/lib/submit-form";
import { authButton, authField } from "../auth-card";
import { FormError } from "../form-message";
import { setNewPassword } from "../login/actions";

export function NewPasswordForm() {
  const [state, action, pending] = useActionState(setNewPassword, undefined);
  return (
    <form
      action={action}
      onSubmit={submitForm(action)}
      className="flex flex-col gap-3"
    >
      <input
        name="password"
        type="password"
        placeholder="New password (min. 6 characters)"
        aria-label="New password"
        required
        minLength={6}
        autoComplete="new-password"
        className={authField}
      />
      <input
        name="confirm"
        type="password"
        placeholder="The same again"
        aria-label="New password again"
        required
        minLength={6}
        autoComplete="new-password"
        className={authField}
      />
      <FormError state={state} />
      <button type="submit" disabled={pending} className={authButton}>
        {pending ? "Saving…" : "Save new password"}
      </button>
    </form>
  );
}
