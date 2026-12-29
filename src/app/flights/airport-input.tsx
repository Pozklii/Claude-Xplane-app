"use client";

import { useEffect, useId, useRef, useState } from "react";
import type { AirportSuggestion } from "@/lib/airport-search";
import { Flag } from "./flag";
import { useAirportSearch } from "./use-airport-search";

const CODE = /^[A-Z0-9-]{2,8}$/i;

/** A box for an airport: takes its code, or suggests airports as a name or
 * city is typed. Under it, the airport the code belongs to, or a warning
 * that we don't know it. Works alone in a form (`name`, `defaultValue`), or
 * driven from outside (`value`, `onChange`). */
export function AirportInput({
  id,
  name,
  defaultValue = "",
  value,
  onChange,
  label,
  placeholder,
  required,
  className,
  unknownHint = "Not an airport we know. You can still save it, but it won't show on the map.",
}: {
  id?: string;
  name?: string;
  defaultValue?: string;
  value?: string;
  onChange?: (value: string) => void;
  /** For screen readers, where there's no visible label. */
  label?: string;
  placeholder?: string;
  required?: boolean;
  className: string;
  unknownHint?: string;
}) {
  const listId = useId();
  const inputRef = useRef<HTMLInputElement>(null);
  const [typed, setTyped] = useState(defaultValue);
  const text = value ?? typed;
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(-1);
  const found = useAirportSearch(text);

  const set = (next: string) => {
    if (value === undefined) setTyped(next);
    onChange?.(next);
  };

  // The form's own reset (after logging a flight) empties this too.
  useEffect(() => {
    const form = inputRef.current?.form;
    if (!form || value !== undefined) return;
    const reset = () => setTyped(defaultValue);
    form.addEventListener("reset", reset);
    return () => form.removeEventListener("reset", reset);
  }, [defaultValue, value]);

  const options = found?.airports ?? [];
  const showList = open && options.length > 0;
  const choose = (airport: AirportSuggestion) => {
    set(airport.code);
    setOpen(false);
    setActive(-1);
  };

  const onKeyDown = (event: React.KeyboardEvent) => {
    if (event.key === "Escape" && showList) {
      event.preventDefault();
      setOpen(false);
    } else if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      if (options.length === 0) return;
      event.preventDefault();
      setOpen(true);
      const step = event.key === "ArrowDown" ? 1 : -1;
      setActive((i) =>
        i < 0 && step < 0
          ? options.length - 1
          : (i + step + options.length) % options.length,
      );
    } else if (event.key === "Enter" && showList && options[active]) {
      event.preventDefault();
      choose(options[active]);
    }
  };

  const exact = found?.exact ?? null;
  const unknown = found !== null && !exact && !showList;

  return (
    <div className="relative min-w-0">
      <input
        ref={inputRef}
        id={id}
        name={name}
        type="text"
        role="combobox"
        aria-label={label}
        aria-expanded={showList}
        aria-controls={listId}
        aria-autocomplete="list"
        aria-activedescendant={
          showList && active >= 0 ? `${listId}-${active}` : undefined
        }
        value={text}
        onChange={(event) => {
          set(event.target.value);
          setOpen(true);
          setActive(-1);
        }}
        onFocus={() => {
          // Nothing to suggest for a code that's already right.
          if (!exact) setOpen(true);
        }}
        onBlur={() => setOpen(false)}
        onKeyDown={onKeyDown}
        placeholder={placeholder}
        required={required}
        maxLength={60}
        autoComplete="off"
        autoCorrect="off"
        spellCheck={false}
        className={`w-full ${className} ${CODE.test(text) && text.length <= 4 ? "uppercase placeholder:normal-case" : ""}`}
      />
      {showList && (
        <ul
          id={listId}
          role="listbox"
          aria-label="Airports"
          // Keeps the box focused while picking.
          onMouseDown={(event) => event.preventDefault()}
          className="m-pop absolute left-0 top-full z-30 mt-1 max-h-72 w-[min(20rem,calc(100vw-3.5rem))] origin-top-left overflow-auto rounded-xl border border-black/[.1] bg-white p-1 shadow-xl shadow-black/10 dark:border-white/[.16] dark:bg-zinc-900 dark:shadow-black/50"
        >
          {options.map((airport, i) => (
            <li
              key={airport.code}
              id={`${listId}-${i}`}
              role="option"
              aria-selected={i === active}
              onClick={() => choose(airport)}
              onMouseEnter={() => setActive(i)}
              className={`flex cursor-pointer items-center gap-2 rounded-lg px-2 py-1.5 text-sm normal-case ${
                i === active ? "bg-sky-100 dark:bg-sky-950" : ""
              }`}
            >
              <Flag country={airport.country} />
              <span className="flex min-w-0 flex-1 flex-col">
                <span className="truncate text-black dark:text-zinc-50">
                  {airport.city || airport.name}
                </span>
                {airport.city && (
                  <span className="truncate text-xs text-zinc-500 dark:text-zinc-400">
                    {airport.name}
                  </span>
                )}
              </span>
              <span className="shrink-0 text-xs font-semibold tabular-nums text-zinc-700 dark:text-zinc-300">
                {airport.code}
                {airport.otherCode && (
                  <span className="font-normal text-zinc-500">
                    {" "}
                    {airport.otherCode}
                  </span>
                )}
              </span>
            </li>
          ))}
        </ul>
      )}
      {exact ? (
        <p
          key={exact.code}
          className="m-fade mt-1 flex items-center gap-1.5 text-xs text-zinc-500 dark:text-zinc-400"
        >
          <Flag country={exact.country} />
          <span className="truncate">
            {exact.name}
            {exact.city && !exact.name.includes(exact.city)
              ? `, ${exact.city}`
              : ""}
          </span>
        </p>
      ) : (
        unknown && (
          <p
            role="status"
            className="m-fade mt-1 text-xs text-amber-700 dark:text-amber-400"
          >
            {CODE.test(text.trim())
              ? unknownHint
              : "Pick an airport from the list, or type its code."}
          </p>
        )
      )}
    </div>
  );
}
