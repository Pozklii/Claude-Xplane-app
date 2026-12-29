import Link from "next/link";
import { planHref } from "./plan-href";

/** On a logged flight: straight to planning it again, or the way back. */
export function FlyAgainLinks({
  from,
  to,
  airline,
  aircraft,
  className = "text-xs font-medium text-blue-700 underline-offset-4 hover:underline dark:text-blue-400",
}: {
  from: string;
  to: string;
  airline: string | null;
  aircraft: string;
  className?: string;
}) {
  return (
    <p className="flex flex-wrap gap-x-4 gap-y-1">
      <Link
        href={planHref({ from, to, airline, aircraft })}
        className={className}
      >
        Fly it again
      </Link>
      {from !== to && (
        <Link
          href={planHref({ from: to, to: from, airline, aircraft })}
          className={className}
        >
          Plan the return
        </Link>
      )}
    </p>
  );
}
