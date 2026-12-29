import { AuthCard } from "../auth-card";
import { ForgotPasswordForm } from "./forgot-password-form";

export const metadata = { title: "Reset your password · Flight World" };

export default async function ForgotPasswordPage(
  props: PageProps<"/forgot-password">,
) {
  const { error } = await props.searchParams;
  return (
    <AuthCard
      title="Reset your password"
      intro="We'll email you a link to choose a new one."
    >
      <ForgotPasswordForm linkFailed={error === "link"} />
    </AuthCard>
  );
}
