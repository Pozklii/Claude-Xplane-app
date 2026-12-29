import styles from "../home.module.css";

// The Flight Map while its flights load: its dark ground and title, with a
// globe's outline where the globe will be.
export default function Loading() {
  return (
    <div
      role="status"
      aria-label="Opening Flight Map"
      className={`${styles.page} relative flex flex-1 flex-col overflow-hidden px-6 pt-10`}
    >
      <p className={`${styles.introHeading} text-3xl font-semibold`}>
        Flight Map
      </p>
      <span className="m-skeleton mt-3 h-4 w-64 max-w-full" />
      <span
        aria-hidden="true"
        className="m-skeleton absolute left-1/2 top-1/2 aspect-square h-[62%] -translate-x-1/2 -translate-y-1/2 !rounded-full lg:left-[calc(50%+250px)]"
      />
    </div>
  );
}
