export type Lang = "en" | "zh";

/** Every page lives under `[...lang]`: English at `/`, Chinese at `/zh/`. */
export const langPaths = () => [
  { params: { lang: undefined }, props: { lang: "en" as Lang } },
  { params: { lang: "zh" }, props: { lang: "zh" as Lang } },
];

/** `page` is "" for home, or a slug such as "privacy". */
export const href = (lang: Lang, page = "") =>
  `${lang === "zh" ? "/zh/" : "/"}${page ? `${page}/` : ""}`;
