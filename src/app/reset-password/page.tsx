import { redirect } from "next/navigation";
import { getCurrentUser } from "@/lib/supabase/user";
import { AuthCard } from "../auth-card";
import { NewPasswordForm } from "./new-password-form";

export const metadata = { title: "Choose a new password · Flight World" };

// Reached from a reset link, which signs you in on the way here
// (/auth/confirm).
export default async function ResetPasswordPage() {
  const user = await getCurrentUser();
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
