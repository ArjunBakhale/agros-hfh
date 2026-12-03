import { z } from "zod";
z.object({
  WEB_READ_TOKEN: z.string().min(32),
  API_INTERNAL_BASE_URL: z.url(),
}).parse(process.env);
