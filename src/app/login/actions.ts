"use server";

import { cookies, headers } from "next/headers";
import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import {
  isAuthRetryableFetchError,
  type AuthError,
} from "@supabase/supabase-js";
import { RESET_COOKIE } from "@/lib/password-reset";
import { safeNext } from "@/lib/safe-next";
import { createClient } from "@/lib/supabase/server";

export type AuthState = { error: string } | undefined;

// A network-level failure (Supabase unreachable — most often a paused
// free-tier project, or a wrong NEXT_PUBLIC_SUPABASE_URL) otherwise
// surfaces as a bare "fetch failed", which says nothing about the cause.
function describeAuthError(error: AuthError) {
  if (isAuthRetryableFetchError(error)) {
    return "Can't reach the sign-in service right now. Please try again in a moment.";
  }
  return error.message;
}

function readCredentials(formData: FormData) {
  return {
    email: String(formData.get("email") ?? ""),
    password: String(formData.get("password") ?? ""),
  };
}

export async function login(
  _prevState: AuthState,
  formData: FormData,
): Promise<AuthState> {
  const { email, password } = readCredentials(formData);
  const supabase = await createClient();

  const { error } = await supabase.auth.signInWithPassword({
    email,
    password,
  });

  if (error) {
    return { error: describeAuthError(error) };
  }

  revalidatePath("/", "layout");
  // Back to the page that asked for signing in, if one did.
  redirect(safeNext(formData.get("next")));
}

export async function signup(
  _prevState: AuthState,
  formData: FormData,
): Promise<AuthState> {
  const { email, password } = readCredentials(formData);
  const supabase = await createClient();

  const { error } = await supabase.auth.signUp({
    email,
    password,
    options: { emailRedirectTo: await confirmUrl() },
  });

  if (error) {
    return { error: describeAuthError(error) };
  }

  revalidatePath("/", "layout");
  redirect("/login?checkEmail=1");
}

// This site's address for emailed links to come back to.
async function confirmUrl(next?: string) {
  const list = await headers();
  const origin = list.get("origin") ?? `https://${list.get("host")}`;
  const url = new URL("/auth/confirm", origin);
  if (next) url.searchParams.set("next", next);
  return url.toString();
}

export type ResetState =
  | { error: string; sentTo?: never }
  | { sentTo: string; error?: never }
  | undefined;

/** Emails a link for choosing a new password. Says the same whether or not
 * there's an account, so it can't be used to find out who has one. */
export async function requestPasswordReset(
  _prevState: ResetState,
  formData: FormData,
): Promise<ResetState> {
  const email = String(formData.get("email") ?? "").trim();
  if (!email) return { error: "Enter your email address." };
  const supabase = await createClient();
  const { error } = await supabase.auth.resetPasswordForEmail(email, {
    redirectTo: await confirmUrl("/reset-password"),
  });
  if (error) return { error: describeAuthError(error) };

  (await cookies()).set(RESET_COOKIE, "1", {
    httpOnly: true,
    sameSite: "lax",
    secure: process.env.NODE_ENV === "production",
    maxAge: 3600,
    path: "/",
  });
  return { sentTo: email };
}

/** Sets a new password for whoever is signed in (as they are after
 * following a reset link). */
export async function setNewPassword(
  _prevState: AuthState,
  formData: FormData,
): Promise<AuthState> {
  const password = String(formData.get("password") ?? "");
  if (password.length < 6) {
    return { error: "Use at least 6 characters." };
  }
  if (password !== String(formData.get("confirm") ?? "")) {
    return { error: "The two passwords don't match." };
  }
  const supabase = await createClient();
  const { error } = await supabase.auth.updateUser({ password });
  if (error) return { error: describeAuthError(error) };

  revalidatePath("/", "layout");
  redirect("/flights");
}

export async function signOut() {
  const supabase = await createClient();
  await supabase.auth.signOut();
  revalidatePath("/", "layout");
  redirect("/");
}
