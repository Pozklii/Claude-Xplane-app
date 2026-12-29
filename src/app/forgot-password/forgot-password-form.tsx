"use client";

import Link from "next/link";
import { useActionState } from "react";
import { submitForm } from "@/lib/submit-form";
import { authButton, authField } from "../auth-card";
import { FormError } from "../form-message";
import { requestPasswordReset } from "../login/actions";

export function ForgotPasswordForm({ linkFailed }: { linkFailed: boolean }) {
  const [state, action, pending] = useActionState(
    requestPasswordReset,
    undefined,
  );

  if (state?.sentTo) {
    return (
      <div
        role="status"
        className="m-pop flex flex-col gap-2 rounded-xl border border-emerald-600/30 bg-emerald-50 p-4 text-center text-sm text-emerald-950 dark:bg-emerald-950/30 dark:text-emerald-100"
      >
        <p className="font-medium">Check your email</p>
        <p>
          If there&apos;s an account for {state.sentTo}, a link to choose a new
          password is on its way. Open it in this browser within the hour.
        </p>
      </div>
    );
  }

  return (
    <form
      action={action}
      onSubmit={submitForm(action)}
      className="flex flex-col gap-3"
    >
      {linkFailed && (
        <p
          role="alert"
          className="m-pop rounded-xl border border-amber-500/40 bg-amber-50 p-3 text-center text-sm text-amber-900 dark:bg-amber-950/40 dark:text-amber-200"
        >
          That reset link didn&apos;t work. Links expire, work once, and need
          opening in the browser that asked for them. Send yourself a new one
          here.
        </p>
      )}
      <input
        name="email"
        type="email"
        placeholder="Email"
        aria-label="Email"
        required
        autoComplete="email"
        className={authField}
      />
      <FormError state={state} />
      <button type="submit" disabled={pending} className={authButton}>
        {pending ? "Sending…" : "Email me a link"}
      </button>
      <Link
        href="/login"
        className="self-center text-sm text-zinc-600 underline-offset-4 hover:text-black hover:underline dark:text-zinc-400 dark:hover:text-zinc-50"
      >
        Back to sign in
      </Link>
    </form>
  );
}
