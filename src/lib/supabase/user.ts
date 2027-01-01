import "server-only";
import { cache } from "react";
import { createClient } from "./server";

export type CurrentUser = { id: string; email: string | null };

/** Who's signed in, or null: asked once per page load, however many parts
 * of the page want to know. The session token's signature is checked here
 * with Supabase's public key, without a trip to its servers (projects still
 * on the older shared-secret keys are asked over the network instead). For
 * showing pages; actions that change something ask Supabase itself. */
export const getCurrentUser = cache(async (): Promise<CurrentUser | null> => {
  const supabase = await createClient();
  const { data } = await supabase.auth.getClaims();
  if (!data) return null;
  return { id: data.claims.sub, email: data.claims.email ?? null };
});
