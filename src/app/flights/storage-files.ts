import "server-only";
import type { createClient } from "@/lib/supabase/server";

/** The names in a storage folder, all of them (a listing stops at 1,000,
 * and at 100 unless told otherwise). */
export async function listFolder(
  supabase: Awaited<ReturnType<typeof createClient>>,
  folder: string,
) {
  const names: string[] = [];
  for (;;) {
    const { data } = await supabase.storage
      .from("flight-media")
      .list(folder, { limit: 1000, offset: names.length });
    names.push(...(data ?? []).map((file) => file.name));
    if (!data || data.length < 1000) return names;
  }
}
