/** "Paris (Roissy-en-France, Val-d'Oise)" → "Paris". */
export const shortCity = (city: string) =>
  city.replace(/\s*\(.*\)$/, "").split(",")[0];
