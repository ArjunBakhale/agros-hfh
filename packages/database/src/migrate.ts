import { migrate } from "drizzle-orm/postgres-js/migrator";
import { fileURLToPath } from "node:url";
import { connect } from "./index.ts";
const { db, close } = connect(process.env.DATABASE_URL!);
try {
  await migrate(db, {
    migrationsFolder: fileURLToPath(new URL("../drizzle/", import.meta.url)),
  });
} finally {
  await close();
}
