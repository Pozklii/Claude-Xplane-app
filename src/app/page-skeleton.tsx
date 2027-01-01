import { SkyPage } from "./app-sky";
import styles from "./home.module.css";

/** Stands in for a page while its flights load, in the page's own shape:
 * the title on the sky, then cards. */
export function PageSkeleton({
  title,
  centered = false,
  width = "max-w-3xl",
}: {
  title: string;
  centered?: boolean;
  width?: string;
}) {
  return (
    <SkyPage>
      <div
        role="status"
        aria-label={`Opening ${title}`}
        className="flex flex-1 flex-col"
      >
        <div className={`${styles.page} ${styles.skyBand}`}>
          <div
            className={`mx-auto flex w-full flex-col gap-3 px-6 pt-12 pb-8 ${centered ? "max-w-5xl items-center" : width}`}
          >
            <p className={`${styles.introHeading} text-3xl font-semibold`}>
              {title}
            </p>
            <span className="m-skeleton h-4 w-64 max-w-full" />
          </div>
        </div>
        <div
          className={`mx-auto flex w-full flex-col gap-6 px-6 pb-12 ${width}`}
        >
          <span className="m-skeleton h-40 w-full" />
          <span className="m-skeleton h-24 w-full" />
          <span className="m-skeleton h-24 w-full" />
        </div>
      </div>
    </SkyPage>
  );
}
