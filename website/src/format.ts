/** Dates render in the page's language; the stamp stays ISO for datetime attributes and JSON-LD. */
export function formatDate(date: Date, localeTag = "en") {
  return new Intl.DateTimeFormat(localeTag, {
    year: "numeric",
    month: "long",
    day: "numeric",
    timeZone: "UTC",
  }).format(date);
}

export function dateStamp(date: Date) {
  return date.toLocaleDateString("en-CA", { timeZone: "UTC" });
}
