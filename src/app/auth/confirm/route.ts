import { type EmailOtpType } from "@supabase/supabase-js";
import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { type NextRequest } from "next/server";
import { RESET_COOKIE } from "@/lib/password-reset";
import { safeNext } from "@/lib/safe-next";
import { createClient } from "@/lib/supabase/server";

// Where the links in Supabase's emails (confirming an account, resetting a
// password) end up: signs the visitor in with whichever kind of proof the
// link carries, then sends them on.
export async function GET(request: NextRequest) {
  const { searchParams } = request.nextUrl;
  const token_hash = searchParams.get("token_hash");
  const type = searchParams.get("type") as EmailOtpType | null;
  const code = searchParams.get("code");

  const cookieStore = await cookies();
  // A reset asked for in this browser (the link itself can lose track of
  // that on the way through Supabase).
  const resetting = type === "recovery" || cookieStore.has(RESET_COOKIE);

  const supabase = await createClient();
  const signedIn =
    token_hash && type
      ? !(await supabase.auth.verifyOtp({ type, token_hash })).error
      : code
        ? !(await supabase.auth.exchangeCodeForSession(code)).error
        : false;

  if (signedIn) {
    cookieStore.delete(RESET_COOKIE);
    redirect(
      safeNext(
        searchParams.get("next"),
        resetting ? "/reset-password" : "/flights",
      ),
    );
  }
  redirect(
    resetting
      ? "/forgot-password?error=link"
      : "/login?error=confirmation-failed",
  );
}
