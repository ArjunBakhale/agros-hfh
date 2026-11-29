import { targetTls } from "@agros/config/task-tls";
import { apiConfig } from "@agros/config";
import { connect } from "@agros/database";
import { Repository } from "./repository.ts";
import { server } from "./server.ts";
const c = apiConfig();
const { db, close } = connect(c.DATABASE_URL);
const app = server(
  new Repository(db, c.ORGANIZATION_ID),
  c.API_SERVICE_TOKEN,
  c.WEB_READ_TOKEN,
  ["staging", "production"].includes(c.ENVIRONMENT) ? targetTls() : undefined,
);
process.once("SIGTERM", async () => {
  await app.close();
  await close();
});
await app.listen({ host: "0.0.0.0", port: c.PORT });
