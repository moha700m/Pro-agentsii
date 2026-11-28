import { z } from "zod";

export const SkillBody = z.object({
  name: z.string().trim().min(1).max(60),
  summary: z.string().max(300).default(""),
  instructions: z.string().trim().min(1).max(12000),
  enabled: z.boolean().default(true),
});

export const slugify = (s: string) => s.toLowerCase().normalize("NFKD").replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "").slice(0, 50) || "skill";
