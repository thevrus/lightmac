import { defineCollection } from "astro:content";
import { glob } from "astro/loaders";
import { z } from "astro/zod";

const articles = defineCollection({
  loader: glob({ base: "./src/content/articles", pattern: "**/*.md" }),
  schema: z.object({
    title: z.string(),
    description: z.string(),
    date: z.coerce.date(),
    updated: z.coerce.date().optional(),
  }),
});

/** One page per folder: what it is, whether it is safe to delete, and what comes back. */
const folders = defineCollection({
  loader: glob({ base: "./src/content/folders", pattern: "**/*.md" }),
  schema: z.object({
    title: z.string(),
    description: z.string(),
    date: z.coerce.date(),
    updated: z.coerce.date().optional(),
    /** The path as people type it, e.g. ~/Library/Developer/Xcode/DerivedData. */
    path: z.string(),
    /** One line: can I delete it? */
    safe: z.string(),
    /** One line: what comes back, and how long it takes. */
    comesBack: z.string(),
    /** One line: what LightMac does with it. */
    lightmac: z.string(),
    /** Size measured on one of our Macs, with the month, e.g. "23 GB (December 2026)". */
    measured: z.string().optional(),
  }),
});

export const collections = { articles, folders };
