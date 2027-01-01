"use client";

/** Shown in place of a page that couldn't load, under the site's header. */
export default function PageError({
  error,
  retry,
}: {
  error: Error & { digest?: string };
  retry: () => void;
}) {
  return (
    <div className="flex flex-1 flex-col items-center justify-center gap-4 px-6 py-24 text-center">
      <h1 className="text-2xl font-semibold text-black dark:text-zinc-50">
        This page couldn&apos;t load
      </h1>
      <p className="max-w-md text-sm text-zinc-600 dark:text-zinc-400">
        Try again in a moment.
        {error.digest ? ` (Error ${error.digest})` : ""}
      </p>
      <button
        type="button"
        onClick={retry}
        className="rounded-full bg-black px-5 py-2 text-sm font-medium text-white dark:bg-white dark:text-black"
      >
        Try again
      </button>
    </div>
  );
}
