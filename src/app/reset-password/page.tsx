import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { AuthCard } from "../auth-card";
import { NewPasswordForm } from "./new-password-form";

export const metadata = { title: "Choose a new password · Flight World" };

// Reached from a reset link, which signs you in on the way here
// (/auth/confirm).
export default async function ResetPasswordPage() {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) redirect("/forgot-password?error=link");

  return (
    <AuthCard
      title="Choose a new password"
      intro={`For ${user.email ?? "your account"}.`}
    >
      <NewPasswordForm />
    </AuthCard>
  );
}
