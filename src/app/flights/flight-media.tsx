"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";

// Supabase's browser code, fetched when a file is first added or removed: a
// visitor only looking never needs it.
const storage = async () => {
  const { createClient } = await import("@/lib/supabase/client");
  return createClient().storage.from("flight-media");
};

export type MediaItem = {
  path: string;
  name: string;
  url: string;
  kind: "image" | "video" | "other";
};

export function sanitizeFilename(name: string) {
  return name.replace(/[^a-zA-Z0-9._-]/g, "_");
}

export function FlightMedia({
  flightId,
  userId,
  items,
  children,
}: {
  flightId: string;
  userId: string;
  items: MediaItem[];
  /** Goes beside the button. */
  children?: React.ReactNode;
}) {
  const router = useRouter();
  const inputRef = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState<"uploading" | "removing" | null>(null);
  // The file whose × was pressed, waiting for a yes.
  const [removing, setRemoving] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  async function handleFiles(fileList: FileList | null) {
    if (!fileList || fileList.length === 0) return;
    setBusy("uploading");
    setError(null);

    for (const file of Array.from(fileList)) {
      const path = `${userId}/${flightId}/${Date.now()}-${sanitizeFilename(file.name)}`;
      const { error: uploadError } = await (await storage()).upload(path, file);

      if (uploadError) {
        setError(uploadError.message);
        break;
      }
    }

    setBusy(null);
    if (inputRef.current) inputRef.current.value = "";
    router.refresh();
  }

  async function handleDelete(path: string) {
    setBusy("removing");
    setError(null);
    const { error: deleteError } = await (await storage()).remove([path]);

    setBusy(null);
    if (deleteError) {
      setError(deleteError.message);
      return;
    }
    setRemoving(null);
    router.refresh();
  }

  return (
    <div className="flex flex-col gap-2">
      {items.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {items.map((item) => (
            <div
              key={item.path}
              className="m-pop group relative h-24 w-24 overflow-hidden rounded-lg border border-black/[.08] bg-zinc-100 dark:border-white/[.145] dark:bg-zinc-900"
            >
              {item.kind === "image" ? (
                <a href={item.url} target="_blank" rel="noopener noreferrer">
                  {/* eslint-disable-next-line @next/next/no-img-element */}
                  <img
                    src={item.url}
                    alt={item.name}
                    loading="lazy"
                    decoding="async"
                    className="h-full w-full object-cover"
                  />
                </a>
              ) : item.kind === "video" ? (
                <video
                  src={item.url}
                  controls
                  preload="metadata"
                  className="h-full w-full object-cover"
                />
              ) : (
                <a
                  href={item.url}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="flex h-full w-full items-center justify-center p-1 text-center text-[10px] text-zinc-600 dark:text-zinc-400"
                >
                  {item.name}
                </a>
              )}
              {removing === item.path ? (
                <div
                  role="group"
                  aria-label={`Remove ${item.name}?`}
                  className="m-fade absolute inset-0 flex flex-col items-center justify-center gap-1.5 bg-black/80 text-xs text-white"
                >
                  <button
                    type="button"
                    onClick={() => handleDelete(item.path)}
                    disabled={busy !== null}
                    className="rounded-full bg-red-600 px-3 py-1 font-medium hover:bg-red-700 disabled:opacity-60"
                  >
                    {busy === "removing" ? "Removing…" : "Remove"}
                  </button>
                  <button
                    type="button"
                    autoFocus
                    onClick={() => setRemoving(null)}
                    disabled={busy !== null}
                    className="rounded-full px-3 py-1 hover:bg-white/15"
                  >
                    Keep
                  </button>
                </div>
              ) : (
                // Always there on a touch screen; with a mouse, on pointing
                // at the picture (or tabbing to the button).
                <button
                  type="button"
                  onClick={() => setRemoving(item.path)}
                  disabled={busy !== null}
                  aria-label={`Remove ${item.name}`}
                  className="absolute right-0 top-0 flex h-9 w-9 items-start justify-end p-1 focus-visible:opacity-100 disabled:opacity-60 [@media(hover:hover)]:opacity-0 [@media(hover:hover)]:group-hover:opacity-100 [@media(hover:hover)]:focus-visible:opacity-100"
                >
                  <span className="flex h-6 w-6 items-center justify-center rounded-full bg-black/75 text-sm leading-none text-white">
                    &times;
                  </span>
                </button>
              )}
            </div>
          ))}
        </div>
      )}

      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <input
          ref={inputRef}
          type="file"
          accept="image/*,video/*"
          multiple
          hidden
          onChange={(e) => handleFiles(e.target.files)}
        />
        <button
          type="button"
          onClick={() => inputRef.current?.click()}
          disabled={busy !== null}
          className="inline-flex items-center gap-1.5 rounded-full border border-black/[.08] px-3 py-1 text-xs font-medium text-zinc-700 transition-colors hover:bg-black/[.04] disabled:opacity-60 dark:border-white/[.145] dark:text-zinc-300 dark:hover:bg-white/10"
        >
          <svg
            viewBox="0 0 16 16"
            width="14"
            height="14"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.4"
            strokeLinejoin="round"
            aria-hidden="true"
          >
            <path d="M2 5.5h2.6L5.8 3.5h4.4l1.2 2H14v7.5H2z" />
            <circle cx="8" cy="9" r="2.2" />
          </svg>
          <span aria-live="polite">
            {busy === "uploading" ? "Uploading…" : "Add photos"}
          </span>
        </button>
        {children}
      </div>
      {error && (
        <p
          role="alert"
          className="m-shake text-xs text-red-600 dark:text-red-400"
        >
          {error}
        </p>
      )}
    </div>
  );
}
